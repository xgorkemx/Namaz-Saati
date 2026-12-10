using System.Collections.Generic;
using UnityEngine;

namespace PortSolano
{
    /// Drivable car built at run time from a VehicleSpec: rigid body with two
    /// box colliders, four wheel colliders under the model's wheel meshes,
    /// automatic gearbox with a torque curve, speed-sensitive steering,
    /// handbrake, aerodynamic drag, anti-roll bars and traction control.
    public class VehicleController : MonoBehaviour
    {
        public const int Layer = 9;
        // The wheel collider carries its share of the body at the spring's
        // target position, so that is where the modelled wheel centre goes.
        const float BumpTravel = 0.12f;     // wheel travel above the static position
        const float DroopTravel = 0.10f;    // and below it

        public VehicleSpec spec;
        public bool HasDriver;
        /// Inputs: set by the keyboard while driven, or by the automated test.
        public bool testInput;
        public float throttle;
        public float brakeInput;
        public float steerInput;
        public bool handbrake;

        public int Gear = 1;                // -1 reverse, 1..n
        public float Rpm;
        public bool EngineOn;
        public bool HeadlightsOn;

        Rigidbody rb;
        readonly WheelCollider[] wheels = new WheelCollider[4];   // FL, FR, RL, RR
        readonly Transform[] visuals = new Transform[4];
        readonly Quaternion[] visualBase = new Quaternion[4];
        readonly Transform[] calipers = new Transform[4];
        readonly Quaternion[] caliperBase = new Quaternion[4];
        readonly Light[] headLights = new Light[2];
        Light brakeLight;
        float steer;
        float shiftCooldown;
        float suspensionDistance;
        bool braking;

        public Rigidbody Body { get { return rb; } }
        public float SpeedKmh { get { return rb.linearVelocity.magnitude * 3.6f; } }
        public float ForwardSpeed { get { return Vector3.Dot(rb.linearVelocity, transform.forward); } }

        public int GroundedWheels
        {
            get
            {
                int n = 0;
                foreach (WheelCollider w in wheels)
                {
                    if (w != null && w.isGrounded)
                        n++;
                }
                return n;
            }
        }

        static Transform FindSuffix(Transform t, string suffix)
        {
            if (t.name.EndsWith(suffix))
                return t;
            foreach (Transform c in t)
            {
                Transform r = FindSuffix(c, suffix);
                if (r != null)
                    return r;
            }
            return null;
        }

        static void SetLayer(Transform t, int layer)
        {
            t.gameObject.layer = layer;
            foreach (Transform c in t)
                SetLayer(c, layer);
        }

        /// Builds a car. Returns null when the model has no usable wheels.
        public static VehicleController Create(VehicleSpec spec, GameObject prefab, Vector3 position, float yaw, Transform parent)
        {
            var go = new GameObject("Vehicle_" + spec.id);
            go.transform.SetParent(parent, false);
            go.transform.SetPositionAndRotation(position, Quaternion.Euler(0f, yaw, 0f));
            var v = go.AddComponent<VehicleController>();
            v.spec = spec;
            if (!v.Build(prefab))
            {
                Destroy(go);
                return null;
            }
            return v;
        }

        bool Build(GameObject prefab)
        {
            GameObject model = Instantiate(prefab, transform);
            model.name = "Model";
            model.transform.localPosition = Vector3.zero;
            model.transform.localRotation = Quaternion.identity;

            string[] names = { spec.frontLeftWheel, spec.frontRightWheel, spec.rearLeftWheel, spec.rearRightWheel };
            string[] tags = { "FL", "FR", "RL", "RR" };
            for (int i = 0; i < 4; i++)
            {
                if (string.IsNullOrEmpty(names[i]))
                    return false;
                visuals[i] = FindSuffix(model.transform, names[i]);
                if (visuals[i] == null)
                    return false;
            }

            rb = gameObject.AddComponent<Rigidbody>();
            rb.mass = spec.mass;
            rb.linearDamping = 0f;          // drag is modelled explicitly
            rb.angularDamping = 0.05f;
            rb.interpolation = RigidbodyInterpolation.Interpolate;
            rb.collisionDetectionMode = CollisionDetectionMode.ContinuousDynamic;

            var slick = new PhysicsMaterial("CarBody");
            slick.dynamicFriction = 0.25f;
            slick.staticFriction = 0.25f;
            slick.bounciness = 0.05f;
            slick.frictionCombine = PhysicsMaterialCombine.Minimum;
            var body = gameObject.AddComponent<BoxCollider>();
            body.size = spec.bodySize;
            body.center = spec.bodyOffset;
            body.sharedMaterial = slick;
            var cabin = gameObject.AddComponent<BoxCollider>();
            cabin.size = spec.cabinSize;
            cabin.center = spec.cabinOffset;
            cabin.sharedMaterial = slick;
            rb.centerOfMass = spec.centerOfMass;

            float sag = Mathf.Clamp(spec.staticSag, 0.04f, 0.14f);
            float springRate = spec.mass * 9.81f / 4f / sag;
            float damper = 2f * 0.62f * Mathf.Sqrt(springRate * spec.mass / 4f);
            suspensionDistance = BumpTravel + DroopTravel;
            float springTarget = DroopTravel / suspensionDistance;
            for (int i = 0; i < 4; i++)
            {
                Vector3 local = transform.InverseTransformPoint(visuals[i].position);
                visualBase[i] = Quaternion.Inverse(transform.rotation) * visuals[i].rotation;
                var wgo = new GameObject("WheelCollider_" + tags[i]);
                wgo.transform.SetParent(transform, false);
                wgo.transform.localPosition = local + Vector3.up * BumpTravel;
                WheelCollider w = wgo.AddComponent<WheelCollider>();
                w.radius = spec.wheelRadius;
                w.mass = 22f;
                w.wheelDampingRate = 0.4f;
                w.suspensionDistance = suspensionDistance;
                JointSpring js = w.suspensionSpring;
                js.spring = springRate;
                js.damper = damper;
                js.targetPosition = springTarget;
                w.suspensionSpring = js;
                w.forceAppPointDistance = Mathf.Max(0.05f, spec.centerOfMass.y - 0.3f);
                w.forwardFriction = Curve(0.35f, 1f, 0.9f, 0.85f, spec.frictionSlip);
                w.sidewaysFriction = Curve(0.2f, 1f, 0.5f, 0.8f, spec.frictionSlip);
                wheels[i] = w;

                if (!string.IsNullOrEmpty(spec.caliperPrefix))
                {
                    calipers[i] = FindSuffix(model.transform, spec.caliperPrefix + tags[i]);
                    if (calipers[i] != null)
                        caliperBase[i] = Quaternion.Inverse(transform.rotation) * calipers[i].rotation;
                }
            }
            wheels[0].ConfigureVehicleSubsteps(5f, 12, 15);

            // lights
            float front = spec.bodyOffset.z + spec.bodySize.z * 0.5f - 0.05f;
            for (int k = 0; k < 2; k++)
            {
                var lg = new GameObject("Headlight");
                lg.transform.SetParent(transform, false);
                lg.transform.localPosition = new Vector3((k == 0 ? -1f : 1f) * spec.bodySize.x * spec.headlightSpread, spec.headlightHeight, front);
                lg.transform.localRotation = Quaternion.Euler(4f, 0f, 0f);
                Light l = lg.AddComponent<Light>();
                l.type = LightType.Spot;
                l.range = 45f;
                l.spotAngle = 56f;
                l.intensity = 4f;
                l.color = new Color(1f, 0.95f, 0.85f);
                l.shadows = LightShadows.None;
                l.enabled = false;
                headLights[k] = l;
            }
            var bg = new GameObject("BrakeLight");
            bg.transform.SetParent(transform, false);
            bg.transform.localPosition = new Vector3(0f, 0.75f, spec.bodyOffset.z - spec.bodySize.z * 0.5f - 0.3f);
            brakeLight = bg.AddComponent<Light>();
            brakeLight.type = LightType.Point;
            brakeLight.range = 3.5f;
            brakeLight.intensity = 2.2f;
            brakeLight.color = new Color(1f, 0.1f, 0.05f);
            brakeLight.shadows = LightShadows.None;
            brakeLight.enabled = false;

            SetLayer(transform, Layer);
            Rpm = 0f;
            return true;
        }

        static WheelFrictionCurve Curve(float extremumSlip, float extremumValue, float asymptoteSlip, float asymptoteValue, float stiffness)
        {
            var c = new WheelFrictionCurve();
            c.extremumSlip = extremumSlip;
            c.extremumValue = extremumValue;
            c.asymptoteSlip = asymptoteSlip;
            c.asymptoteValue = asymptoteValue;
            c.stiffness = stiffness;
            return c;
        }

        public void SetDriver(bool on)
        {
            HasDriver = on;
            rb.WakeUp();
            EngineOn = on;              // the engine starts as the driver gets in
            if (!on)
            {
                throttle = 0f;
                brakeInput = 0f;
                Gear = 1;
                SetHeadlights(false);
            }
        }

        public void SetHeadlights(bool on)
        {
            HeadlightsOn = on;
            foreach (Light l in headLights)
            {
                if (l != null)
                    l.enabled = on;
            }
        }

        public void Teleport(Vector3 position, float yaw)
        {
            rb.position = position;
            rb.rotation = Quaternion.Euler(0f, yaw, 0f);
            transform.SetPositionAndRotation(position, Quaternion.Euler(0f, yaw, 0f));
            rb.linearVelocity = Vector3.zero;
            rb.angularVelocity = Vector3.zero;
            steer = 0f;
            Gear = 1;
        }

        public Vector3 DoorPosition { get { return transform.TransformPoint(spec.driverDoorOffset); } }

        void Update()
        {
            if (testInput)
                return;
            if (!HasDriver || Game.Paused)
            {
                throttle = 0f;
                brakeInput = 0f;
                steerInput = Mathf.MoveTowards(steerInput, 0f, Time.deltaTime * 4f);
                handbrake = !HasDriver;
                return;
            }
            throttle = Input.GetKey(KeyCode.W) || Input.GetKey(KeyCode.UpArrow) ? 1f : 0f;
            brakeInput = Input.GetKey(KeyCode.S) || Input.GetKey(KeyCode.DownArrow) ? 1f : 0f;
            float target = (Input.GetKey(KeyCode.D) || Input.GetKey(KeyCode.RightArrow) ? 1f : 0f)
                - (Input.GetKey(KeyCode.A) || Input.GetKey(KeyCode.LeftArrow) ? 1f : 0f);
            steerInput = Mathf.MoveTowards(steerInput, target, Time.deltaTime * (Mathf.Abs(target) > 0.01f ? 6f : 8f));
            handbrake = Input.GetKey(KeyCode.Space);
            // R: put a stuck or overturned car back on its wheels
            if (Input.GetKeyDown(KeyCode.R))
                Teleport(transform.position + Vector3.up * 0.6f, transform.eulerAngles.y);
            if (Input.GetKeyDown(KeyCode.H))
                SetHeadlights(!HeadlightsOn);
        }

        float TorqueCurve(float r)
        {
            // normalised torque: builds from idle, peaks mid-range, falls to the redline
            float x = (r - spec.idleRpm) / (spec.redlineRpm - spec.idleRpm);
            return Mathf.Clamp(0.62f + 0.75f * x - 0.55f * x * x, 0.35f, 1f);
        }

        void UpdateGearbox(float speed)
        {
            if (!EngineOn)
            {
                Rpm = Mathf.Lerp(Rpm, 0f, 0.08f);
                return;
            }
            float wheelRpm = Mathf.Abs(speed) / spec.wheelRadius * 60f / (2f * Mathf.PI);
            if (Gear > 0)
            {
                Gear = Mathf.Min(Gear, spec.gearRatios.Length);
                float engine = wheelRpm * spec.gearRatios[Gear - 1] * spec.finalDrive;
                if (shiftCooldown <= 0f)
                {
                    if (engine > spec.redlineRpm * 0.9f && Gear < spec.gearRatios.Length)
                    {
                        Gear++;
                        shiftCooldown = 0.45f;
                    }
                    else if (engine < spec.redlineRpm * 0.36f && Gear > 1)
                    {
                        Gear--;
                        shiftCooldown = 0.45f;
                    }
                }
                engine = wheelRpm * spec.gearRatios[Gear - 1] * spec.finalDrive;
                float freeRev = spec.idleRpm + throttle * (spec.redlineRpm - spec.idleRpm) * 0.5f;
                float target = GroundedWheels > 0 ? Mathf.Max(engine, spec.idleRpm) : freeRev;
                if (throttle > 0.05f && Mathf.Abs(speed) < 3f)
                    target = Mathf.Max(target, spec.idleRpm + 1400f * throttle);    // clutch slip on launch
                Rpm = Mathf.Lerp(Rpm, Mathf.Clamp(target, spec.idleRpm, spec.redlineRpm), 0.25f);
            }
            else
            {
                float target = spec.idleRpm + wheelRpm * spec.gearRatios[0] * spec.finalDrive * 0.8f;
                Rpm = Mathf.Lerp(Rpm, Mathf.Clamp(target, spec.idleRpm, spec.redlineRpm * 0.6f), 0.2f);
            }
        }

        void FixedUpdate()
        {
            float dt = Time.fixedDeltaTime;
            float speed = ForwardSpeed;
            float absSpeed = Mathf.Abs(speed);
            float kmh = absSpeed * 3.6f;
            shiftCooldown -= dt;

            float drive = 0f;
            float brake = 0f;
            if (HasDriver)
            {
                if (throttle > 0.05f)
                {
                    if (speed < -1f)
                        brake = throttle;
                    else if (EngineOn)
                    {
                        if (Gear <= 0)
                            Gear = 1;
                        drive = throttle;
                    }
                }
                if (brakeInput > 0.05f)
                {
                    if (speed > 1f)
                        brake = Mathf.Max(brake, brakeInput);
                    else if (EngineOn)
                    {
                        Gear = -1;
                        drive = -brakeInput;
                    }
                }
            }
            braking = brake > 0.05f || (handbrake && HasDriver);

            UpdateGearbox(speed);
            float force = 0f;
            if (drive > 0f && Gear > 0)
            {
                force = spec.maxEngineForce * TorqueCurve(Rpm) * spec.gearRatios[Gear - 1] / spec.gearRatios[0] * drive;
                if (kmh > spec.maxSpeedKmh)
                    force = 0f;
            }
            else if (drive < 0f)
            {
                force = -spec.maxEngineForce * 0.55f * -drive;
                if (kmh > spec.reverseSpeedKmh)
                    force = 0f;
            }
            int driven = (spec.driveFront ? 2 : 0) + (spec.driveRear ? 2 : 0);
            float torque = force * spec.wheelRadius / Mathf.Max(driven, 1);

            // brake torque that would stop the car at roughly 1 g, shared 60/40
            float brakeTotal = brake * spec.mass * 10.5f * spec.wheelRadius * (spec.brakeForce / 50f);
            bool park = !HasDriver;
            bool hand = handbrake || park;
            float maxSteer = Mathf.Lerp(spec.maxSteerDeg, spec.highSpeedSteerDeg, Mathf.Clamp01(kmh / 140f));
            steer = Mathf.MoveTowards(steer, maxSteer * steerInput, spec.steerSpeed * Mathf.Rad2Deg * dt);

            for (int i = 0; i < 4; i++)
            {
                WheelCollider w = wheels[i];
                bool frontWheel = i < 2;
                bool isDriven = frontWheel ? spec.driveFront : spec.driveRear;
                float t = isDriven ? torque : 0f;
                WheelHit hit;
                if (isDriven && t != 0f && w.GetGroundHit(out hit))
                {
                    // traction control: back off as the tyre passes its grip peak
                    float slip = Mathf.Abs(hit.forwardSlip);
                    t *= Mathf.Clamp01(1f - (slip - 0.3f) / 0.3f);
                }
                w.motorTorque = t;
                float b = brakeTotal * (frontWheel ? 0.30f : 0.20f);
                if (park)
                    b = spec.mass * 6f * spec.wheelRadius;
                else if (hand && !frontWheel)
                    b = Mathf.Max(b, spec.mass * 9f * spec.wheelRadius);
                else if (drive == 0f && brake == 0f)
                    b = 12f;                 // rolling resistance of the driveline
                w.brakeTorque = b;
                if (frontWheel)
                    w.steerAngle = steer;
                else
                {
                    WheelFrictionCurve side = w.sidewaysFriction;
                    float want = handbrake && HasDriver ? spec.rearHandbrakeSlip : spec.frictionSlip;
                    if (Mathf.Abs(side.stiffness - want) > 0.001f)
                    {
                        side.stiffness = want;
                        w.sidewaysFriction = side;
                    }
                }
            }
            AntiRoll(wheels[0], wheels[1]);
            AntiRoll(wheels[2], wheels[3]);

            // aerodynamic drag, rolling resistance and a little downforce
            Vector3 vel = rb.linearVelocity;
            rb.AddForce(-vel * vel.magnitude * 0.42f - vel * 8f);
            rb.AddForce(-transform.up * absSpeed * absSpeed * 0.9f);

            if (brakeLight != null)
                brakeLight.enabled = braking;
        }

        void AntiRoll(WheelCollider left, WheelCollider right)
        {
            WheelHit hit;
            float travelL = 1f, travelR = 1f;
            bool gl = left.GetGroundHit(out hit);
            if (gl)
                travelL = (-left.transform.InverseTransformPoint(hit.point).y - left.radius) / suspensionDistance;
            bool gr = right.GetGroundHit(out hit);
            if (gr)
                travelR = (-right.transform.InverseTransformPoint(hit.point).y - right.radius) / suspensionDistance;
            float f = (travelL - travelR) * spec.mass * 4.5f;
            if (gl)
                rb.AddForceAtPosition(left.transform.up * -f, left.transform.position);
            if (gr)
                rb.AddForceAtPosition(right.transform.up * f, right.transform.position);
        }

        void LateUpdate()
        {
            for (int i = 0; i < 4; i++)
            {
                if (wheels[i] == null || visuals[i] == null)
                    continue;
                Vector3 pos;
                Quaternion rot;
                wheels[i].GetWorldPose(out pos, out rot);
                visuals[i].SetPositionAndRotation(pos, rot * visualBase[i]);
                if (calipers[i] != null)
                    calipers[i].SetPositionAndRotation(pos, transform.rotation * Quaternion.Euler(0f, wheels[i].steerAngle, 0f) * caliperBase[i]);
            }
        }
    }
}
