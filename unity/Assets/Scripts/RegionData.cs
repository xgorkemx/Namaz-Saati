using System.Collections.Generic;

namespace PortSolano
{
    // Region files written by tools/osm/osm_to_region.py (data/regions/*.json).
    // Coordinates are metres: X = east, Z = south (the Godot convention); the
    // Unity scene uses (x, y, -z).

    public class TriLayer
    {
        public float[] v;   // x, z pairs
        public int[] i;     // triangle indices
    }

    public class HeightGrid
    {
        public float x0;
        public float z0;
        public float step = 10f;
        public int nx;
        public int nz;
        public float[] h;
    }

    public class BuildingData
    {
        public float[] p;           // footprint, x, z pairs
        public float h = 12f;       // height
        public string k = "building";
        public float s;             // seed
        public string n;
        public float[] f;           // indices of street-facing edges
        public string r;            // roof kind ("hip")
        public float[] ob;          // oriented box of the footprint: centre x, z, axis x, z, length, width
        public float hp;            // 1 = drawn from its 3D parts
    }

    public class PartData
    {
        public float[] p;
        public float h0;
        public float h;
        public string rs;
        public string c;
        public float pb = -1f;      // parent building index
    }

    public class VehicleSpawnData
    {
        public string vehicle;          // res://data/vehicles/<id>.tres
        public float[] position;
        public float yaw_degrees;
    }

    public class BridgeData
    {
        public string k;            // road class
        public float w = 6f;        // deck width
        public float[] p;           // centre line, x, z pairs
    }

    public class SpawnData
    {
        public float[] position;
        public float yaw_degrees;
    }

    public class RegionData
    {
        public string id;
        public string name;
        public string attribution;
        public float kerb = 0.12f;
        public Dictionary<string, TriLayer> ground;
        public HeightGrid terrain;
        public List<BuildingData> buildings;
        public List<PartData> parts;
        public List<float[]> curbs;
        public List<float[]> quay;
        public List<BridgeData> bridges;
        public List<VehicleSpawnData> vehicle_spawns;
        public float[] trees;       // x, z pairs
        public float[] lamps;       // x, z, yaw (degrees) triples
        public SpawnData player_spawn;
    }
}
