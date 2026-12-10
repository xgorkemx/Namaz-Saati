using System.Collections.Generic;
using System.IO;
using UnityEngine;

namespace PortSolano
{
    /// Spawns the region's parked cars and handles getting in and out (F).
    public class VehicleSystem : MonoBehaviour
    {
        public PlayerController player;
        public OrbitCamera orbit;
        public readonly List<VehicleController> vehicles = new List<VehicleController>();
        public VehicleController Current { get; private set; }
        public VehicleController Nearby { get; private set; }
        public int ModelTriangles;

        static readonly Color[] Paints =
        {
            new Color(0.45f, 0.04f, 0.05f), new Color(0.85f, 0.85f, 0.83f), new Color(0.03f, 0.03f, 0.035f),
            new Color(0.55f, 0.57f, 0.60f), new Color(0.05f, 0.10f, 0.25f), new Color(0.05f, 0.18f, 0.12f),
        };

        readonly Dictionary<string, VehicleSpec> specs = new Dictionary<string, VehicleSpec>();
        readonly Dictionary<string, GameObject> prefabs = new Dictionary<string, GameObject>();
        readonly Dictionary<string, Material> paintCache = new Dictionary<string, Material>();
        readonly List<VehicleSpec> usable = new List<VehicleSpec>();
        Material glass, lens, tailLens;
        float savedDistance, savedPivot;

        public void Load()
        {
            glass = Resources.Load<Material>("Imported/CarGlass");
            lens = Resources.Load<Material>("Imported/CarLens");
            tailLens = Resources.Load<Material>("Imported/CarTailLens");
            foreach (KeyValuePair<string, VehicleSpec> kv in VehicleSpec.LoadAll(Path.Combine(Application.streamingAssetsPath, "vehicles")))
            {
                specs[kv.Key] = kv.Value;
                string res = kv.Value.ResourcePath;
                if (res == "")
                    continue;
                var prefab = Resources.Load<GameObject>(res);
                if (prefab == null)
                    continue;
                prefabs[kv.Key] = prefab;
                usable.Add(kv.Value);
            }
            usable.Sort((a, b) => string.CompareOrdinal(a.id, b.id));
        }

        public int UsableModels { get { return usable.Count; } }

        /// Spec for a spawn entry ("res://data/vehicles/x.tres"); specs whose
        /// model is not available fall back to the usable ones in turn.
        VehicleSpec SpecFor(string resource, int index, out GameObject prefab)
        {
            string file = Path.GetFileName(resource ?? "");
            VehicleSpec s;
            if (specs.TryGetValue(file, out s) && prefabs.TryGetValue(file, out prefab))
                return s;
            prefab = null;
            if (usable.Count == 0)
                return null;
            s = usable[index % usable.Count];
            foreach (KeyValuePair<string, VehicleSpec> kv in specs)
            {
                if (kv.Value == s)
                    prefab = prefabs[kv.Key];
            }
            return s;
        }

        public VehicleController Spawn(string resource, Vector3 position, float yaw, int index)
        {
            GameObject prefab;
            VehicleSpec spec = SpecFor(resource, index, out prefab);
            if (spec == null || prefab == null)
                return null;
            VehicleController v = VehicleController.Create(spec, prefab, position, yaw, transform);
            if (v == null)
                return null;
            ApplyMaterials(v, index);
            vehicles.Add(v);
            return v;
        }

        /// Glass and lamp lenses become transparent; every car after the first
        /// of its model gets another paint colour.
        void ApplyMaterials(VehicleController v, int index)
        {
            int paint = index % (Paints.Length + 1) - 1;       // -1 keeps the model's own colour
            foreach (Renderer r in v.GetComponentsInChildren<Renderer>(true))
            {
                Material[] mats = r.sharedMaterials;
                bool changed = false;
                for (int i = 0; i < mats.Length; i++)
                {
                    if (mats[i] == null)
                        continue;
                    string n = mats[i].name;
                    Material swap = null;
                    if (n == "Glass")
                        swap = glass;
                    else if (n == "LightLens")
                        swap = lens;
                    else if (n == "TailLens")
                        swap = tailLens;
                    else if (n == "Paint")
                    {
                        string key = v.spec.id + ":" + paint;
                        if (!paintCache.TryGetValue(key, out swap))
                        {
                            swap = new Material(mats[i]);
                            swap.name = "Paint";
                            if (paint >= 0)
                            {
                                if (swap.HasProperty("baseColorFactor"))
                                    swap.SetColor("baseColorFactor", Paints[paint].linear);
                                else
                                    swap.color = Paints[paint];
                            }
                            // glossy lacquer
                            if (swap.HasProperty("roughnessFactor"))
                                swap.SetFloat("roughnessFactor", 0.28f);
                            paintCache[key] = swap;
                        }
                    }
                    if (swap != null)
                    {
                        mats[i] = swap;
                        changed = true;
                    }
                }
                if (changed)
                    r.sharedMaterials = mats;
                var mf = r.GetComponent<MeshFilter>();
                if (mf != null && mf.sharedMesh != null && index == 0)
                {
                    for (int sub = 0; sub < mf.sharedMesh.subMeshCount; sub++)
                        ModelTriangles += (int)(mf.sharedMesh.GetIndexCount(sub) / 3);
                }
            }
        }

        public bool Enter(VehicleController v)
        {
            if (v == null || Current != null || v.HasDriver)
                return false;
            Current = v;
            v.SetDriver(true);
            player.SetDriving(v.transform, v.spec.seatOffset);
            seatFit = 0.35f;
            if (orbit != null)
            {
                savedDistance = orbit.distance;
                savedPivot = orbit.pivotHeight;
                orbit.target = v.transform;
                orbit.follow = v.transform;
                orbit.pivotHeight = 1.25f;
                orbit.distance = 6.5f;
                orbit.pitch = 12f;
                orbit.yaw = v.transform.eulerAngles.y;
            }
            return true;
        }

        /// Leaves the car (only below 4 m/s unless forced).
        public bool Exit(bool force)
        {
            VehicleController v = Current;
            if (v == null || (!force && v.Body.linearVelocity.magnitude > 4f))
                return false;
            // free spot: driver side, passenger side, behind, then the roof
            Vector3[] spots = { new Vector3(-1.55f, 0.95f, 0.1f), new Vector3(1.55f, 0.95f, 0.1f), new Vector3(0f, 0.95f, -3.2f), new Vector3(0f, 2.4f, 0f) };
            Vector3 exit = v.transform.position + Vector3.up * 1.1f;
            int mask = ~((1 << 2) | (1 << VehicleController.Layer));
            foreach (Vector3 local in spots)
            {
                Vector3 p = v.transform.TransformPoint(local);
                p.y = Mathf.Max(p.y, v.transform.position.y + 0.95f);
                if (!Physics.CheckCapsule(p + Vector3.up * 0.55f, p - Vector3.up * 0.55f, 0.32f, mask, QueryTriggerInteraction.Ignore))
                {
                    exit = p - Vector3.up * 0.9f;
                    break;
                }
            }
            v.SetDriver(false);
            Current = null;
            player.StopDriving(exit, v.transform.eulerAngles.y);
            if (orbit != null)
            {
                orbit.target = player.transform;
                orbit.follow = null;
                orbit.distance = savedDistance;
                orbit.pivotHeight = savedPivot;
            }
            return true;
        }

        float seatFit;
        public float HeadHeight { get; private set; }

        static Transform FindBone(Transform t, string name)
        {
            if (string.Equals(t.name, name, System.StringComparison.OrdinalIgnoreCase))
                return t;
            foreach (Transform c in t)
            {
                Transform r = FindBone(c, name);
                if (r != null)
                    return r;
            }
            return null;
        }

        /// Once the seated pose has blended in, lowers the driver until the
        /// head clears the roof of low cars.
        void LateUpdate()
        {
            if (Current == null || seatFit <= 0f)
                return;
            seatFit -= Time.deltaTime;
            if (seatFit > 0f)
                return;
            Transform head = FindBone(player.transform, "head");
            if (head == null)
                return;
            VehicleSpec s = Current.spec;
            float limit = s.cabinOffset.y + s.cabinSize.y * 0.5f - 0.26f;
            float y = Current.transform.InverseTransformPoint(head.position).y;
            if (y > limit)
            {
                player.transform.localPosition += Vector3.down * (y - limit);
                y = limit;
            }
            HeadHeight = y;
        }

        void Update()
        {
            Nearby = null;
            if (player == null)
                return;
            if (Current == null)
            {
                float best = 3.4f * 3.4f;
                Vector3 p = player.transform.position;
                foreach (VehicleController v in vehicles)
                {
                    if (v == null)
                        continue;
                    float d = Mathf.Min((v.DoorPosition - p).sqrMagnitude, (v.transform.position - p).sqrMagnitude * 0.6f);
                    if (d < best)
                    {
                        best = d;
                        Nearby = v;
                    }
                }
            }
            if (Game.Paused || !Input.GetKeyDown(KeyCode.F))
                return;
            if (Current != null)
                Exit(false);
            else if (Nearby != null)
                Enter(Nearby);
        }
    }
}
