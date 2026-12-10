using UnityEngine;

namespace PortSolano
{
    /// Mouse-orbit follow camera with a collision boom.
    public class OrbitCamera : MonoBehaviour
    {
        public Transform target;
        public float yaw;
        public float pitch = 14f;
        public float distance = 4.6f;
        public float sensitivity = 2.2f;
        public float pivotHeight = 1.5f;
        /// While set (a driven car), the camera swings back behind it when the mouse is left alone.
        public Transform follow;
        float idle;

        static float Axis(string axis)
        {
            try
            {
                return Input.GetAxisRaw(axis);
            }
            catch (System.ArgumentException)
            {
                return 0f;
            }
        }

        void LateUpdate()
        {
            if (target == null)
                return;
            if (!Game.Paused)
            {
                float mx = Axis("Mouse X");
                float my = Axis("Mouse Y");
                yaw += mx * sensitivity;
                pitch = Mathf.Clamp(pitch - my * sensitivity, -35f, 75f);
                idle = Mathf.Abs(mx) + Mathf.Abs(my) > 0.01f ? 0f : idle + Time.deltaTime;
                if (follow != null && idle > 1.2f)
                {
                    Vector3 f = follow.forward;
                    f.y = 0f;
                    if (f.sqrMagnitude > 0.01f)
                        yaw = Mathf.LerpAngle(yaw, Mathf.Atan2(f.x, f.z) * Mathf.Rad2Deg, Mathf.Clamp01(Time.deltaTime * 2.5f));
                }
                distance = Mathf.Clamp(distance - Input.mouseScrollDelta.y * 0.6f, 1.6f, 18f);
            }
            Vector3 pivot = target.position + Vector3.up * pivotHeight;
            Quaternion rot = Quaternion.Euler(pitch, yaw, 0f);
            Vector3 back = rot * Vector3.back;
            float d = distance;
            RaycastHit hit;
            int mask = ~((1 << 2) | (1 << VehicleController.Layer));
            if (Physics.SphereCast(pivot, 0.22f, back, out hit, distance, mask, QueryTriggerInteraction.Ignore))
                d = Mathf.Max(0.35f, hit.distance);
            transform.position = pivot + back * d;
            transform.rotation = rot;
        }
    }
}
