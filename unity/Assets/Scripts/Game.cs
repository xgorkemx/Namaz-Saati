using System;
using System.Collections;
using System.Diagnostics;
using System.IO;
using Newtonsoft.Json;
using UnityEngine;
using UnityEngine.Rendering;
using Debug = UnityEngine.Debug;

namespace PortSolano
{
    /// Entry point: no hand-made scene objects are needed, the whole game is
    /// created from code after the (empty) scene has loaded.
    public static class Bootstrap
    {
        [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.AfterSceneLoad)]
        static void Init()
        {
            if (Game.Instance != null)
                return;
            Debug.Log("[PortSolano] bootstrap " + Game.Version);
            foreach (string a in Environment.GetCommandLineArgs())
            {
                if (a == "--shots")
                    Application.runInBackground = true;     // test windows have no focus
            }
            var go = new GameObject("PortSolano");
            UnityEngine.Object.DontDestroyOnLoad(go);
            go.AddComponent<Game>();
        }
    }

    public class Game : MonoBehaviour
    {
        public const string Version = "Unity U1";
        public const string RegionId = "istanbul_beyoglu";

        public static Game Instance { get; private set; }
        public static bool Paused { get; private set; }

        string status = "Yükleniyor…";
        string regionName = "";
        string attribution = "";
        string stats = "";
        bool loaded;
        bool showHelp = true;
        float fps;
        float fpsTimer;
        int fpsFrames;
        PlayerController player;
        GUIStyle labelStyle;
        GUIStyle titleStyle;
        GUIStyle buttonStyle;

        void Awake()
        {
            Instance = this;
        }

        IEnumerator Start()
        {
            QualitySettings.vSyncCount = 1;
            QualitySettings.antiAliasing = 4;
            QualitySettings.shadows = UnityEngine.ShadowQuality.All;
            QualitySettings.shadowDistance = 220f;
            QualitySettings.shadowCascades = 4;
            QualitySettings.shadowResolution = UnityEngine.ShadowResolution.VeryHigh;
            if (!string.IsNullOrEmpty(Arg("--shots")))
            {
                // automated test on a software renderer: no vsync, cheap shadows
                QualitySettings.vSyncCount = 0;
                QualitySettings.antiAliasing = 0;
                QualitySettings.shadowCascades = 2;
                QualitySettings.shadowResolution = UnityEngine.ShadowResolution.Medium;
            }
            SetupSky();
            Debug.Log("[PortSolano] loading " + RegionId);
            // show the loading text for a frame before the blocking load
            yield return null;
            yield return null;
            bool ok = false;
            try
            {
                LoadWorld();
                ok = true;
            }
            catch (Exception e)
            {
                status = "HATA: " + e.Message;
                Debug.LogException(e);
            }
            if (!ok)
                yield break;
            loaded = true;
            SetPaused(false);
            string shots = Arg("--shots");
            if (!string.IsNullOrEmpty(shots))
                StartCoroutine(AutoTest(shots));
        }

        static string Arg(string name)
        {
            string[] args = Environment.GetCommandLineArgs();
            for (int i = 0; i < args.Length - 1; i++)
            {
                if (args[i] == name)
                    return args[i + 1];
            }
            return null;
        }

        /// --shots <folder>: walks and sprints for a few seconds, logs the
        /// result, saves screenshots from several viewpoints and quits.
        IEnumerator AutoTest(string dir)
        {
            Directory.CreateDirectory(dir);
            var orbit = cam.GetComponent<OrbitCamera>();
            for (int i = 0; i < 90; i++)
                yield return null;
            Vector3 p0 = player.transform.position;
            Debug.Log(string.Format("[PortSolano][test] spawn pos={0} grounded={1}", p0.ToString("F2"), player.Grounded));
            yield return Shot(dir, "01_spawn");

            // character close-ups: front and side while idle
            orbit.enabled = false;
            Transform model = player.transform.Find("Model");
            if (model != null)
            {
                bool any = false;
                Bounds b = new Bounds(player.transform.position, Vector3.zero);
                foreach (Renderer r in model.GetComponentsInChildren<Renderer>())
                {
                    if (!any) { b = r.bounds; any = true; }
                    else b.Encapsulate(r.bounds);
                }
                Debug.Log(string.Format("[PortSolano][test] character bounds: height={0:F2} m, feet at {1:F2} (player y={2:F2}), size={3}",
                    b.size.y, b.min.y, player.transform.position.y, b.size.ToString("F2")));
            }
            yield return CloseUp(dir, "01b_character_front", player.transform.forward * 2.4f);
            yield return CloseUp(dir, "01c_character_side", player.transform.right * 2.4f);
            orbit.enabled = true;

            player.testWish = player.transform.forward;
            float t = 0f;
            while (t < 2f) { t += Time.deltaTime; yield return null; }
            orbit.enabled = false;
            if (model != null)
            {
                Transform hl = FindDeep(model, "hand_l");
                Transform hr = FindDeep(model, "hand_r");
                if (hl != null && hr != null)
                    Debug.Log(string.Format("[PortSolano][test] walking: hands {0:F2} m apart (T-pose is about 1.5), hand height above feet {1:F2} m",
                        Vector3.Distance(hl.position, hr.position), hl.position.y - player.transform.position.y));
            }
            yield return CloseUp(dir, "01d_character_walk", player.transform.right * 2.6f - player.transform.forward * 0.4f);
            orbit.enabled = true;
            while (t < 4f) { t += Time.deltaTime; yield return null; }
            Vector3 p1 = player.transform.position;
            Debug.Log(string.Format("[PortSolano][test] walk 4s moved={0:F2} m (expected about {1:F1}) grounded={2}",
                Vector3.Distance(p0, p1), 4f * player.walkSpeed, player.Grounded));
            player.testSprint = true;
            t = 0f;
            float peak = 0f;
            while (t < 3f)
            {
                t += Time.deltaTime;
                peak = Mathf.Max(peak, player.PlanarSpeed);
                yield return null;
            }
            Debug.Log(string.Format("[PortSolano][test] sprint peak planar speed={0:F2} m/s (sprintSpeed {1:F1})", peak, player.sprintSpeed));
            Vector3 p2 = player.transform.position;
            Debug.Log(string.Format("[PortSolano][test] sprint 3s moved={0:F2} m (expected about {1:F1}) pos={2}",
                Vector3.Distance(p1, p2), 3f * player.sprintSpeed, p2.ToString("F2")));
            player.testWish = Vector3.zero;
            player.testSprint = false;
            yield return Shot(dir, "02_after_walk");

            orbit.enabled = false;
            Vector3 c = player.transform.position;
            Vector3[] eyes =
            {
                c + new Vector3(-90f, 80f, -90f), c + new Vector3(140f, 45f, 60f),
                c + new Vector3(8f, 2.2f, 14f), c + new Vector3(-400f, 260f, 300f),
                c + new Vector3(30f, 6f, -45f), c + new Vector3(-60f, 14f, 20f),
            };
            for (int i = 0; i < eyes.Length; i++)
            {
                cam.transform.position = eyes[i];
                cam.transform.LookAt(c + Vector3.up * 3f);
                yield return Shot(dir, "0" + (i + 3) + "_view");
            }
            // roofscape from above and a street-level look at the facades
            cam.transform.position = c + new Vector3(-35f, 38f, -30f);
            cam.transform.LookAt(c + new Vector3(25f, 8f, 30f));
            yield return Shot(dir, "08b_roofs");
            cam.transform.position = c + new Vector3(60f, 55f, 70f);
            cam.transform.LookAt(c + new Vector3(-10f, 10f, -10f));
            yield return Shot(dir, "08c_roofs");
            // nearest street tree and the first bridge
            if (regionData != null && regionData.trees != null && regionData.trees.Length >= 2)
            {
                float best = float.MaxValue;
                Vector3 tree = c;
                for (int i = 0; i + 1 < regionData.trees.Length; i += 2)
                {
                    var q = new Vector3(regionData.trees[i], 0f, -regionData.trees[i + 1]);
                    float d = (q.x - c.x) * (q.x - c.x) + (q.z - c.z) * (q.z - c.z);
                    if (d < best) { best = d; tree = q; }
                }
                tree.y = regionBuilder.HeightAt(tree.x, -tree.z);
                Debug.Log(string.Format("[PortSolano][test] nearest tree at {0}, {1:F0} m away", tree.ToString("F1"), Mathf.Sqrt(best)));
                cam.transform.position = tree + new Vector3(7f, 3.5f, 9f);
                cam.transform.LookAt(tree + Vector3.up * 3.5f);
                yield return Shot(dir, "09_tree");
            }
            if (regionData != null && regionData.bridges != null && regionData.bridges.Count > 0)
            {
                float[] bp = regionData.bridges[0].p;
                int mid = (bp.Length / 4) * 2;
                var m = new Vector3(bp[mid], 0f, -bp[mid + 1]);
                var a = new Vector3(bp[0], 0f, -bp[1]);
                Vector3 along = (m - a).normalized;
                Vector3 side = new Vector3(-along.z, 0f, along.x);
                cam.transform.position = m + side * 70f - along * 40f + Vector3.up * 28f;
                cam.transform.LookAt(m + Vector3.up * 4f);
                yield return Shot(dir, "10_bridge");
                cam.transform.position = m - along * 30f + Vector3.up * 14f + side * 2f;
                cam.transform.LookAt(m + Vector3.up * 5f);
                yield return Shot(dir, "11_bridge_deck");
            }
            if (kitRenderer != null)
                Debug.Log(string.Format("[PortSolano][test] kit drawn: {0} instances in {1} batches", kitRenderer.DrawnInstances, kitRenderer.DrawnBatches));
            Debug.Log(string.Format("[PortSolano][test] done fps={0:F1}", fps));
            Application.Quit();
        }

        static Transform FindDeep(Transform t, string name)
        {
            if (t.name == name)
                return t;
            foreach (Transform c in t)
            {
                Transform r = FindDeep(c, name);
                if (r != null)
                    return r;
            }
            return null;
        }

        IEnumerator CloseUp(string dir, string name, Vector3 offset)
        {
            Vector3 chest = player.transform.position + Vector3.up * 1.05f;
            cam.transform.position = chest + offset + Vector3.up * 0.25f;
            cam.transform.LookAt(chest);
            yield return Shot(dir, name);
        }

        IEnumerator Shot(string dir, string name)
        {
            yield return null;
            ScreenCapture.CaptureScreenshot(Path.Combine(dir, name + ".png"));
            yield return null;
            yield return null;
        }

        Light sun;
        Camera cam;
        KitRenderer kitRenderer;
        RegionData regionData;
        RegionBuilder regionBuilder;

        void SetupSky()
        {
            sun = null;
            foreach (Light l in FindObjectsByType<Light>(FindObjectsSortMode.None))
            {
                if (l.type == LightType.Directional)
                {
                    sun = l;
                    break;
                }
            }
            if (sun == null)
            {
                var lg = new GameObject("Sun");
                sun = lg.AddComponent<Light>();
                sun.type = LightType.Directional;
            }
            sun.transform.rotation = Quaternion.Euler(48f, -35f, 0f);
            sun.color = new Color(1f, 0.96f, 0.88f);
            sun.intensity = 1.05f;
            sun.shadows = LightShadows.Soft;
            sun.shadowStrength = 0.85f;
            sun.shadowBias = 0.05f;
            sun.shadowNormalBias = 0.4f;

            cam = Camera.main;
            if (cam == null)
            {
                var cg = new GameObject("Main Camera");
                cg.tag = "MainCamera";
                cam = cg.AddComponent<Camera>();
                cg.AddComponent<AudioListener>();
            }
            cam.nearClipPlane = 0.2f;
            cam.farClipPlane = 4000f;
            cam.fieldOfView = 62f;
            cam.allowMSAA = true;
            cam.transform.position = new Vector3(0f, 120f, -200f);

            RenderSettings.fog = true;
            RenderSettings.fogMode = FogMode.ExponentialSquared;
            RenderSettings.fogDensity = 0.00075f;
            RenderSettings.fogColor = new Color(0.69f, 0.76f, 0.83f);
            RenderSettings.ambientMode = AmbientMode.Trilight;
            RenderSettings.ambientSkyColor = new Color(0.55f, 0.63f, 0.74f);
            RenderSettings.ambientEquatorColor = new Color(0.46f, 0.47f, 0.48f);
            RenderSettings.ambientGroundColor = new Color(0.22f, 0.21f, 0.19f);
        }

        void LoadWorld()
        {
            var watch = Stopwatch.StartNew();
            string path = Path.Combine(Application.streamingAssetsPath, "regions", RegionId + ".json");
            if (!File.Exists(path))
                throw new FileNotFoundException("Bölge verisi bulunamadı: " + path);
            RegionData data = JsonConvert.DeserializeObject<RegionData>(File.ReadAllText(path));
            if (data == null)
                throw new InvalidDataException("Bölge verisi okunamadı: " + path);
            float parseMs = watch.ElapsedMilliseconds;
            regionName = data.name ?? RegionId;
            attribution = data.attribution ?? "";

            Shader shader = Resources.Load<Shader>("Shaders/CityLit");
            if (shader == null)
                shader = Shader.Find("PortSolano/CityLit");
            if (shader == null)
                throw new InvalidOperationException("CityLit shader bulunamadı");
            var cityMat = new Material(shader);
            cityMat.name = "City";
            var waterMat = new Material(shader);
            waterMat.name = "Water";
            waterMat.SetColor("_Color", new Color(0.06f, 0.17f, 0.22f));
            waterMat.SetFloat("_Glossiness", 0.92f);
            waterMat.SetFloat("_Windows", 0f);
            var playerMat = new Material(shader);
            playerMat.name = "Player";
            playerMat.SetColor("_Color", new Color(0.75f, 0.2f, 0.16f));
            playerMat.SetFloat("_Glossiness", 0.3f);
            playerMat.SetFloat("_Windows", 0f);

            var root = new GameObject("Region_" + RegionId);
            Shader.SetGlobalFloat("_CityNight", 0f);
            var kit = root.AddComponent<KitRenderer>();
            kit.cam = cam;
            kit.material = Resources.Load<Material>("Imported/KitMaterial");
            kit.LoadMeshes(Resources.Load<GameObject>("Imported/facade_kit"));
            if (!kit.HasModules)
                Debug.LogWarning("[PortSolano] facade kit not found: flat facades only");
            kitRenderer = kit;
            var builder = new RegionBuilder(data, cityMat, waterMat, root.transform, kit);
            builder.Build();
            regionData = data;
            regionBuilder = builder;
            int trees, lamps;
            CityProps.Build(data, builder, root.transform, out trees, out lamps);
            var cull = new float[32];
            cull[CityProps.PropLayer] = CityProps.PropDistance;
            cam.layerCullDistances = cull;
            cam.layerCullSpherical = true;
            Debug.Log(string.Format("[PortSolano] props: {0} trees, {1} lamps; {2} mosques, {3} minarets, {4} bridges",
                trees, lamps, builder.MosqueCount, builder.MinaretCount, builder.BridgeCount));

            // player
            float sx = 0f, sz = 0f, yaw = 0f;
            if (data.player_spawn != null && data.player_spawn.position != null && data.player_spawn.position.Length >= 3)
            {
                sx = data.player_spawn.position[0];
                sz = data.player_spawn.position[2];
                yaw = -data.player_spawn.yaw_degrees;
            }
            Vector3 spawn = new Vector3(sx, builder.HeightAt(sx, sz) + data.kerb + 0.3f, -sz);
            var pg = new GameObject("Player");
            pg.layer = 2;   // Ignore Raycast: the camera boom skips the player
            pg.transform.position = spawn;
            pg.transform.rotation = Quaternion.Euler(0f, yaw, 0f);
            var cc = pg.AddComponent<CharacterController>();
            cc.height = 1.75f;
            cc.radius = 0.3f;
            cc.center = new Vector3(0f, 0.875f, 0f);
            cc.stepOffset = 0.35f;
            cc.slopeLimit = 50f;
            cc.skinWidth = 0.03f;
            player = pg.AddComponent<PlayerController>();
            if (!SpawnCharacterModel(pg))
            {
                // fallback: a capsule with a block that shows the facing
                var body = GameObject.CreatePrimitive(PrimitiveType.Capsule);
                body.name = "Body";
                body.layer = 2;
                var bodyCol = body.GetComponent<Collider>();
                if (bodyCol != null)
                    Destroy(bodyCol);
                body.transform.SetParent(pg.transform, false);
                body.transform.localPosition = new Vector3(0f, 0.875f, 0f);
                body.transform.localScale = new Vector3(0.6f, 0.875f, 0.6f);
                body.GetComponent<MeshRenderer>().sharedMaterial = playerMat;
                var nose = GameObject.CreatePrimitive(PrimitiveType.Cube);
                nose.name = "Facing";
                nose.layer = 2;
                var noseCol = nose.GetComponent<Collider>();
                if (noseCol != null)
                    Destroy(noseCol);
                nose.transform.SetParent(pg.transform, false);
                nose.transform.localPosition = new Vector3(0f, 1.45f, 0.28f);
                nose.transform.localScale = new Vector3(0.3f, 0.12f, 0.2f);
                nose.GetComponent<MeshRenderer>().sharedMaterial = waterMat;
            }

            player.cam = cam.transform;
            player.spawn = spawn;
            var orbit = cam.gameObject.GetComponent<OrbitCamera>();
            if (orbit == null)
                orbit = cam.gameObject.AddComponent<OrbitCamera>();
            orbit.target = pg.transform;
            orbit.yaw = yaw;

            watch.Stop();
            stats = string.Format("{0} bina · {1:N0} üçgen · {4:N0} cephe modülü ({5:N0} duvar) · yükleme {2:F1} sn (json {3:F1} sn)",
                builder.BuildingCount, builder.TriangleCount, watch.ElapsedMilliseconds / 1000f, parseMs / 1000f,
                builder.KitModuleCount, builder.KitWallCount);
            status = "";
            Debug.Log("[PortSolano] " + regionName + ": " + stats);
            Debug.Log(string.Format("[PortSolano] building details: {0} cornices, {1} penthouses, {2} roof items, {3} tanks, {4} chimneys",
                builder.CorniceCount, builder.PenthouseCount, builder.RoofClutterCount, builder.RoofTankCount, builder.ChimneyCount));
        }

        /// The player model (Blender character on the Universal Animation
        /// Library skeleton) with its animation graph. False when the
        /// imported assets are missing.
        bool SpawnCharacterModel(GameObject playerObject)
        {
            var prefab = Resources.Load<GameObject>("Imported/character/solano_female");
            AnimationClip[] clips = Resources.LoadAll<AnimationClip>("Imported/anim/UAL1_Standard");
            if (prefab == null)
            {
                Debug.LogWarning("[PortSolano] character model not found: capsule");
                return false;
            }
            GameObject model = Instantiate(prefab, playerObject.transform);
            model.name = "Model";
            model.transform.localPosition = Vector3.zero;
            model.transform.localRotation = Quaternion.identity;
            // The animation clips address the bones as Armature/root/...; the
            // importer drops that node when it is the only scene root.
            Transform rootBone = model.transform.Find("root");
            if (model.transform.Find("Armature") == null && rootBone != null)
            {
                Transform armature = new GameObject("Armature").transform;
                armature.SetParent(model.transform, false);
                rootBone.SetParent(armature, false);
            }
            foreach (Transform t in model.GetComponentsInChildren<Transform>(true))
                t.gameObject.layer = 2;
            foreach (SkinnedMeshRenderer smr in model.GetComponentsInChildren<SkinnedMeshRenderer>(true))
                smr.updateWhenOffscreen = true;
            var animator = model.GetComponent<Animator>();
            if (animator == null)
                animator = model.AddComponent<Animator>();
            animator.runtimeAnimatorController = null;
            var anim = model.AddComponent<CharacterAnimator>();
            anim.player = player;
            anim.Setup(animator, clips);
            Debug.Log(string.Format("[PortSolano] character: {0} renderers, {1} clips, animation {2}",
                model.GetComponentsInChildren<Renderer>(true).Length, clips.Length,
                anim.Ready ? "ready" : "missing " + anim.Missing));
            return true;
        }

        public static void SetPaused(bool value)
        {
            Paused = value;
            Cursor.lockState = value ? CursorLockMode.None : CursorLockMode.Locked;
            Cursor.visible = value;
        }

        void Update()
        {
            fpsFrames++;
            fpsTimer += Time.unscaledDeltaTime;
            if (fpsTimer >= 0.5f)
            {
                fps = fpsFrames / fpsTimer;
                fpsFrames = 0;
                fpsTimer = 0f;
            }
            if (!loaded)
                return;
            if (Input.GetKeyDown(KeyCode.Escape))
                SetPaused(!Paused);
            if (Input.GetKeyDown(KeyCode.F1))
                showHelp = !showHelp;
            if (Input.GetKeyDown(KeyCode.F11))
                Screen.fullScreen = !Screen.fullScreen;
        }

        void OnGUI()
        {
            if (labelStyle == null)
            {
                labelStyle = new GUIStyle(GUI.skin.label);
                labelStyle.fontSize = 18;
                labelStyle.normal.textColor = Color.white;
                titleStyle = new GUIStyle(labelStyle);
                titleStyle.fontSize = 30;
                titleStyle.alignment = TextAnchor.MiddleCenter;
                buttonStyle = new GUIStyle(GUI.skin.button);
                buttonStyle.fontSize = 22;
            }
            float s = Mathf.Max(0.5f, Screen.height / 1080f);
            GUI.matrix = Matrix4x4.TRS(Vector3.zero, Quaternion.identity, new Vector3(s, s, 1f));
            float w = Screen.width / s;
            float h = Screen.height / s;

            if (!loaded)
            {
                GUI.Label(new Rect(0f, h * 0.5f - 40f, w, 80f), "Port Solano\n" + status, titleStyle);
                return;
            }

            Shadow(new Rect(16f, 12f, 900f, 28f), string.Format("Port Solano ({0}) — {1} — {2:F0} FPS", Version, regionName, fps));
            Shadow(new Rect(16f, 38f, 900f, 28f), stats);
            if (showHelp)
            {
                Shadow(new Rect(16f, 76f, 900f, 28f), "W A S D: yürü · Shift: koş · Alt: hafif koşu · Boşluk: zıpla");
                Shadow(new Rect(16f, 102f, 900f, 28f), "Fare: kamera · Tekerlek: yakınlık · R: başlangıca dön · Esc: menü · F1: yardım · F11: tam ekran");
            }
            Shadow(new Rect(16f, h - 36f, 900f, 28f), attribution);

            if (Paused)
            {
                GUI.Box(new Rect(w * 0.5f - 220f, h * 0.5f - 150f, 440f, 300f), "");
                GUI.Label(new Rect(w * 0.5f - 220f, h * 0.5f - 135f, 440f, 50f), "Duraklatıldı", titleStyle);
                if (GUI.Button(new Rect(w * 0.5f - 160f, h * 0.5f - 60f, 320f, 54f), "Devam", buttonStyle))
                    SetPaused(false);
                if (GUI.Button(new Rect(w * 0.5f - 160f, h * 0.5f + 6f, 320f, 54f), "Başlangıca dön", buttonStyle))
                {
                    if (player != null)
                        player.Respawn();
                    SetPaused(false);
                }
                if (GUI.Button(new Rect(w * 0.5f - 160f, h * 0.5f + 72f, 320f, 54f), "Çıkış", buttonStyle))
                    Application.Quit();
            }
        }

        void Shadow(Rect r, string text)
        {
            if (string.IsNullOrEmpty(text))
                return;
            Color old = GUI.color;
            GUI.color = new Color(0f, 0f, 0f, 0.8f);
            GUI.Label(new Rect(r.x + 1.5f, r.y + 1.5f, r.width, r.height), text, labelStyle);
            GUI.color = old;
            GUI.Label(r, text, labelStyle);
        }
    }
}
