using System.Collections.Generic;
using UnityEngine;

namespace PortSolano
{
    /// Street trees and street lamps of a region: imported models placed as
    /// plain instances on a layer with a limited draw distance.
    public static class CityProps
    {
        public const int PropLayer = 8;
        public const float PropDistance = 320f;
        static readonly string[] StreetTrees = { "CommonTree_1", "CommonTree_2", "CommonTree_3", "CommonTree_5" };

        static void SetLayer(GameObject go, int layer)
        {
            foreach (Transform t in go.GetComponentsInChildren<Transform>(true))
                t.gameObject.layer = layer;
        }

        /// Returns trees and lamps placed.
        public static void Build(RegionData data, RegionBuilder terrain, Transform root, out int trees, out int lamps)
        {
            trees = 0;
            lamps = 0;
            var rng = new System.Random(20261210);
            var parent = new GameObject("Props").transform;
            parent.SetParent(root, false);

            var treePrefabs = new List<GameObject>();
            foreach (string name in StreetTrees)
            {
                var prefab = Resources.Load<GameObject>("Imported/nature/" + name);
                if (prefab != null)
                    treePrefabs.Add(prefab);
            }
            if (data.trees != null && treePrefabs.Count > 0)
            {
                for (int i = 0; i + 1 < data.trees.Length; i += 2)
                {
                    float x = data.trees[i];
                    float z = data.trees[i + 1];
                    GameObject prefab = treePrefabs[rng.Next(treePrefabs.Count)];
                    float yaw = (float)rng.NextDouble() * 360f;
                    float scale = Mathf.Lerp(0.75f, 1.1f, (float)rng.NextDouble());
                    var go = Object.Instantiate(prefab, new Vector3(x, terrain.HeightAt(x, z) + data.kerb, -z),
                        Quaternion.Euler(0f, yaw, 0f), parent);
                    go.transform.localScale = prefab.transform.localScale * scale;
                    SetLayer(go, PropLayer);
                    var box = go.AddComponent<BoxCollider>();
                    box.center = new Vector3(0f, 1.5f, 0f);
                    box.size = new Vector3(0.45f, 3f, 0.45f);
                    trees++;
                }
            }

            var lamp = Resources.Load<GameObject>("Imported/street_lamp_01/street_lamp_01_1k");
            if (data.lamps != null && lamp != null)
            {
                for (int i = 0; i + 2 < data.lamps.Length; i += 3)
                {
                    float x = data.lamps[i];
                    float z = data.lamps[i + 1];
                    // data yaw is right-handed around Y; the imported model is mirrored in X
                    float yaw = 180f - data.lamps[i + 2];
                    var go = Object.Instantiate(lamp, new Vector3(x, terrain.HeightAt(x, z) + data.kerb, -z),
                        Quaternion.Euler(0f, yaw, 0f), parent);
                    SetLayer(go, PropLayer);
                    var box = go.AddComponent<BoxCollider>();
                    box.center = new Vector3(0f, 1.5f, 0f);
                    box.size = new Vector3(0.25f, 3f, 0.25f);
                    lamps++;
                }
            }
        }
    }
}
