using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace PortSolano
{
    /// Draws the facade kit modules with GPU instancing. Instances are grouped
    /// per 100 m tile and module; a tile is drawn while it is inside the kit
    /// range and the camera frustum. Beyond the range the flat wall behind the
    /// modules (with the shader window grid) is what remains visible.
    public class KitRenderer : MonoBehaviour
    {
        public const int MaxBatch = 1023;
        static readonly int CustomId = Shader.PropertyToID("_Custom");

        class Chunk
        {
            public Mesh mesh;
            public Matrix4x4[] matrices;
            public MaterialPropertyBlock block;
            public int count;
        }

        class Tile
        {
            public Bounds bounds;
            public bool hasBounds;
            public readonly Dictionary<string, List<Matrix4x4>> matrices = new Dictionary<string, List<Matrix4x4>>();
            public readonly Dictionary<string, List<Vector4>> custom = new Dictionary<string, List<Vector4>>();
            public readonly List<Chunk> chunks = new List<Chunk>();
        }

        public Material material;
        public float range = 200f;
        public Camera cam;
        public int InstanceCount { get; private set; }
        public int DrawnInstances { get; private set; }
        public int DrawnBatches { get; private set; }

        readonly Dictionary<string, Mesh> meshes = new Dictionary<string, Mesh>();
        readonly Dictionary<long, Tile> tiles = new Dictionary<long, Tile>();
        readonly List<Tile> ready = new List<Tile>();
        readonly Plane[] planes = new Plane[6];

        public bool HasModules { get { return meshes.Count > 0 && material != null; } }

        public bool Has(string module)
        {
            return meshes.ContainsKey(module);
        }

        /// Collects the module meshes of the imported kit model by node name.
        public void LoadMeshes(GameObject kitPrefab)
        {
            if (kitPrefab == null)
                return;
            foreach (MeshFilter mf in kitPrefab.GetComponentsInChildren<MeshFilter>(true))
            {
                if (mf.sharedMesh != null)
                    meshes[mf.gameObject.name] = mf.sharedMesh;
            }
        }

        public void Add(long tileKey, string module, Matrix4x4 matrix, Vector4 custom)
        {
            Tile tile;
            if (!tiles.TryGetValue(tileKey, out tile))
            {
                tile = new Tile();
                tiles[tileKey] = tile;
            }
            List<Matrix4x4> ms;
            if (!tile.matrices.TryGetValue(module, out ms))
            {
                ms = new List<Matrix4x4>();
                tile.matrices[module] = ms;
                tile.custom[module] = new List<Vector4>();
            }
            ms.Add(matrix);
            tile.custom[module].Add(custom);
            Vector3 p = matrix.GetColumn(3);
            var b = new Bounds(p + Vector3.up * 2f, new Vector3(8f, 8f, 8f));
            if (tile.hasBounds)
                tile.bounds.Encapsulate(b);
            else
            {
                tile.bounds = b;
                tile.hasBounds = true;
            }
            InstanceCount++;
        }

        /// Packs the collected instances into draw batches.
        public void Finish()
        {
            foreach (Tile tile in tiles.Values)
            {
                foreach (KeyValuePair<string, List<Matrix4x4>> kv in tile.matrices)
                {
                    Mesh mesh;
                    if (!meshes.TryGetValue(kv.Key, out mesh))
                        continue;
                    List<Matrix4x4> ms = kv.Value;
                    List<Vector4> cs = tile.custom[kv.Key];
                    for (int start = 0; start < ms.Count; start += MaxBatch)
                    {
                        int n = Mathf.Min(MaxBatch, ms.Count - start);
                        var chunk = new Chunk();
                        chunk.mesh = mesh;
                        chunk.count = n;
                        chunk.matrices = new Matrix4x4[n];
                        ms.CopyTo(start, chunk.matrices, 0, n);
                        var c = new Vector4[n];
                        cs.CopyTo(start, c, 0, n);
                        chunk.block = new MaterialPropertyBlock();
                        chunk.block.SetVectorArray(CustomId, c);
                        tile.chunks.Add(chunk);
                    }
                }
                tile.matrices.Clear();
                tile.custom.Clear();
                if (tile.chunks.Count > 0)
                    ready.Add(tile);
            }
            tiles.Clear();
        }

        void LateUpdate()
        {
            DrawnInstances = 0;
            DrawnBatches = 0;
            if (material == null || cam == null || range <= 0f)
                return;
            Vector3 eye = cam.transform.position;
            GeometryUtility.CalculateFrustumPlanes(cam, planes);
            float r2 = range * range;
            for (int t = 0; t < ready.Count; t++)
            {
                Tile tile = ready[t];
                if (tile.bounds.SqrDistance(eye) > r2)
                    continue;
                if (!GeometryUtility.TestPlanesAABB(planes, tile.bounds))
                    continue;
                for (int k = 0; k < tile.chunks.Count; k++)
                {
                    Chunk c = tile.chunks[k];
                    for (int sub = 0; sub < c.mesh.subMeshCount; sub++)
                        Graphics.DrawMeshInstanced(c.mesh, sub, material, c.matrices, c.count, c.block,
                            ShadowCastingMode.Off, true, 0, null, LightProbeUsage.Off);
                    DrawnInstances += c.count;
                    DrawnBatches++;
                }
            }
        }
    }
}
