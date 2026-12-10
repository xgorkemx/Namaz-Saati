using System.Collections.Generic;
using System.Globalization;
using System.IO;
using UnityEngine;

namespace PortSolano
{
    /// Data definition of a drivable car, read from the repository's
    /// data/vehicles/*.tres files (copied to StreamingAssets/vehicles at build
    /// time). Model-local vectors are converted from the source convention
    /// (+x = left) to Unity (+x = right).
    public class VehicleSpec
    {
        public string id = "sedan";
        public string displayName = "Sedan";
        public string modelPath = "";
        public string frontLeftWheel = "_FrontLeftWheel";
        public string frontRightWheel = "_FrontRightWheel";
        public string rearLeftWheel = "";
        public string rearRightWheel = "";
        public string caliperPrefix = "";

        public Vector3 seatOffset = new Vector3(-0.38f, 0.25f, 0.05f);
        public Vector3 driverDoorOffset = new Vector3(-1.05f, 0.5f, 0.15f);
        public float headlightHeight = 0.62f;
        public float headlightSpread = 0.33f;

        public float mass = 1320f;
        public Vector3 centerOfMass = new Vector3(0f, 0.38f, 0.05f);
        public Vector3 bodySize = new Vector3(1.78f, 0.62f, 4.15f);
        public Vector3 bodyOffset = new Vector3(0f, 0.55f, 0f);
        public Vector3 cabinSize = new Vector3(1.55f, 0.42f, 2.1f);
        public Vector3 cabinOffset = new Vector3(0f, 1.0f, -0.25f);

        public float maxEngineForce = 8200f;     // N at the wheels, first gear peak
        public float maxSpeedKmh = 182f;
        public float reverseSpeedKmh = 32f;
        public float[] gearRatios = { 3.4f, 2.15f, 1.5f, 1.12f, 0.88f, 0.72f };
        public float finalDrive = 3.6f;
        public float idleRpm = 850f;
        public float redlineRpm = 6600f;
        public bool driveRear = true;
        public bool driveFront = false;

        public float brakeForce = 46f;
        public float maxSteerDeg = 34f;
        public float highSpeedSteerDeg = 8f;
        public float steerSpeed = 3.2f;          // rad/s

        public float wheelRadius = 0.262f;
        public float staticSag = 0.1f;
        public float frictionSlip = 1.0f;
        public float rearHandbrakeSlip = 0.45f;

        /// Resources path of the imported model ("" when the model type is not supported).
        public string ResourcePath
        {
            get
            {
                if (!modelPath.EndsWith(".glb") && !modelPath.EndsWith(".gltf"))
                    return "";
                return "Imported/vehicles/" + Path.GetFileNameWithoutExtension(modelPath);
            }
        }

        static float F(string s)
        {
            float v;
            return float.TryParse(s.Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out v) ? v : 0f;
        }

        static float[] Numbers(string value)
        {
            int a = value.IndexOf('(');
            int b = value.LastIndexOf(')');
            if (a < 0 || b <= a)
                return new float[0];
            string[] parts = value.Substring(a + 1, b - a - 1).Split(',');
            var r = new List<float>();
            foreach (string p in parts)
            {
                if (p.Trim().Length > 0)
                    r.Add(F(p));
            }
            return r.ToArray();
        }

        static Vector3 Local(string value, Vector3 fallback)
        {
            float[] n = Numbers(value);
            return n.Length >= 3 ? new Vector3(-n[0], n[1], n[2]) : fallback;
        }

        static Vector3 Size(string value, Vector3 fallback)
        {
            float[] n = Numbers(value);
            return n.Length >= 3 ? new Vector3(n[0], n[1], n[2]) : fallback;
        }

        public static VehicleSpec Parse(string text)
        {
            var s = new VehicleSpec();
            foreach (string raw in text.Split('\n'))
            {
                string line = raw.Trim();
                int eq = line.IndexOf(" = ");
                if (eq <= 0 || line.StartsWith("["))
                    continue;
                string key = line.Substring(0, eq);
                string v = line.Substring(eq + 3).Trim();
                string str = v.Trim('"');
                switch (key)
                {
                    case "id": s.id = str; break;
                    case "display_name": s.displayName = str; break;
                    case "model_path": s.modelPath = str; break;
                    case "front_left_wheel": s.frontLeftWheel = str; break;
                    case "front_right_wheel": s.frontRightWheel = str; break;
                    case "rear_left_wheel": s.rearLeftWheel = str; break;
                    case "rear_right_wheel": s.rearRightWheel = str; break;
                    case "caliper_prefix": s.caliperPrefix = str; break;
                    case "seat_offset": s.seatOffset = Local(v, s.seatOffset); break;
                    case "driver_door_offset": s.driverDoorOffset = Local(v, s.driverDoorOffset); break;
                    case "headlight_height": s.headlightHeight = F(v); break;
                    case "headlight_spread": s.headlightSpread = F(v); break;
                    case "mass": s.mass = F(v); break;
                    case "center_of_mass": s.centerOfMass = Local(v, s.centerOfMass); break;
                    case "body_size": s.bodySize = Size(v, s.bodySize); break;
                    case "body_offset": s.bodyOffset = Local(v, s.bodyOffset); break;
                    case "cabin_size": s.cabinSize = Size(v, s.cabinSize); break;
                    case "cabin_offset": s.cabinOffset = Local(v, s.cabinOffset); break;
                    case "max_engine_force": s.maxEngineForce = F(v); break;
                    case "max_speed_kmh": s.maxSpeedKmh = F(v); break;
                    case "reverse_speed_kmh": s.reverseSpeedKmh = F(v); break;
                    case "gear_ratios":
                        float[] g = Numbers(v);
                        if (g.Length > 0)
                            s.gearRatios = g;
                        break;
                    case "final_drive": s.finalDrive = F(v); break;
                    case "idle_rpm": s.idleRpm = F(v); break;
                    case "redline_rpm": s.redlineRpm = F(v); break;
                    case "drive_rear": s.driveRear = v == "true"; break;
                    case "drive_front": s.driveFront = v == "true"; break;
                    case "brake_force": s.brakeForce = F(v); break;
                    case "max_steer_deg": s.maxSteerDeg = F(v); break;
                    case "high_speed_steer_deg": s.highSpeedSteerDeg = F(v); break;
                    case "steer_speed": s.steerSpeed = F(v); break;
                    case "wheel_radius": s.wheelRadius = F(v); break;
                    case "static_sag": s.staticSag = F(v); break;
                    case "friction_slip": s.frictionSlip = F(v); break;
                    case "rear_handbrake_slip": s.rearHandbrakeSlip = F(v); break;
                }
            }
            return s;
        }

        /// Reads every *.tres under `dir`, keyed by file name ("aurora_gt.tres").
        public static Dictionary<string, VehicleSpec> LoadAll(string dir)
        {
            var result = new Dictionary<string, VehicleSpec>();
            if (!Directory.Exists(dir))
                return result;
            foreach (string file in Directory.GetFiles(dir, "*.tres"))
                result[Path.GetFileName(file)] = Parse(File.ReadAllText(file));
            return result;
        }
    }
}
