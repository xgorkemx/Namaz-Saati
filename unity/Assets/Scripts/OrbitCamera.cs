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
                yaw += Axis("Mouse X") * sensitivity;
                pitch = Mathf.Clamp(pitch - Axis("Mouse Y") * sensitivity, -35f, 75f);
                distance = Mathf.Clamp(distance - Input.mouseScrollDelta.y * 0.6f, 1.6f, 14f);
            }
            Vector3 pivot = target.position + Vector3.up * pivotHeight;
            Quaternion rot = Quaternion.Euler(pitch, yaw, 0f);
            Vector3 back = rot * Vector3.back;
            float d = distance;
            RaycastHit hit;
            int mask = ~(1 << 2);
            if (Physics.SphereCast(pivot, 0.22f, back, out hit, distance, mask, QueryTriggerInteraction.Ignore))
                d = Mathf.Max(0.35f, hit.distance);
            transform.position = pivot + back * d;
            transform.rotation = rot;
        }
    }
}
