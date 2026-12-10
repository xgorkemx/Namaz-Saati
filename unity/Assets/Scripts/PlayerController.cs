using UnityEngine;

namespace PortSolano
{
    /// Third-person walking: walks by default, Shift sprints, Alt jogs.
    [RequireComponent(typeof(CharacterController))]
    public class PlayerController : MonoBehaviour
    {
        public Transform cam;
        public Vector3 spawn;
        public float walkSpeed = 1.9f;
        public float jogSpeed = 4.2f;
        public float sprintSpeed = 6.8f;
        public float jumpVelocity = 4.9f;
        public float gravity = 9.8f;
        public float acceleration = 14f;
        public float turnSpeed = 10f;

        /// Automated test: walk in this world direction instead of reading the keyboard.
        public Vector3 testWish;
        public bool testSprint;

        CharacterController cc;
        Vector3 planar;
        float vy;

        public bool Driving { get; private set; }
        public bool Grounded { get { return cc != null && cc.isGrounded; } }
        public float PlanarSpeed { get { return planar.magnitude; } }

        void Awake()
        {
            cc = GetComponent<CharacterController>();
        }

        public void Respawn()
        {
            cc.enabled = false;
            transform.position = spawn;
            cc.enabled = true;
            planar = Vector3.zero;
            vy = 0f;
        }

        /// Sits the character in a car: no walking, no collision, carried by the seat.
        public void SetDriving(Transform vehicle, Vector3 seat)
        {
            Driving = true;
            cc.enabled = false;
            planar = Vector3.zero;
            vy = 0f;
            transform.SetParent(vehicle, false);
            transform.localPosition = seat;
            transform.localRotation = Quaternion.identity;
        }

        public void StopDriving(Vector3 position, float yaw)
        {
            transform.SetParent(null, true);
            transform.SetPositionAndRotation(position, Quaternion.Euler(0f, yaw, 0f));
            transform.localScale = Vector3.one;
            cc.enabled = true;
            Driving = false;
        }

        void Update()
        {
            if (Driving)
                return;
            float dt = Time.deltaTime;
            Vector3 wish = Vector3.zero;
            bool jump = false;
            float target = walkSpeed;
            if (!Game.Paused)
            {
                float ix = (Input.GetKey(KeyCode.D) ? 1f : 0f) - (Input.GetKey(KeyCode.A) ? 1f : 0f);
                float iz = (Input.GetKey(KeyCode.W) ? 1f : 0f) - (Input.GetKey(KeyCode.S) ? 1f : 0f);
                Vector3 f = cam != null ? cam.forward : Vector3.forward;
                Vector3 r = cam != null ? cam.right : Vector3.right;
                f.y = 0f;
                r.y = 0f;
                if (f.sqrMagnitude < 1e-4f)
                    f = transform.forward;
                f.Normalize();
                r.Normalize();
                wish = f * iz + r * ix;
                if (wish.sqrMagnitude > 1f)
                    wish.Normalize();
                if (Input.GetKey(KeyCode.LeftShift) || Input.GetKey(KeyCode.RightShift))
                    target = sprintSpeed;
                else if (Input.GetKey(KeyCode.LeftAlt))
                    target = jogSpeed;
                jump = Input.GetKeyDown(KeyCode.Space);
                if (Input.GetKeyDown(KeyCode.R))
                {
                    Respawn();
                    return;
                }
            }

            if (testWish.sqrMagnitude > 0.01f)
            {
                wish = testWish.normalized;
                target = testSprint ? sprintSpeed : walkSpeed;
            }

            float accel = cc.isGrounded ? acceleration : acceleration * 0.35f;
            planar = Vector3.MoveTowards(planar, wish * target, accel * dt);
            if (cc.isGrounded)
            {
                if (vy < 0f)
                    vy = -2f;
                if (jump)
                    vy = jumpVelocity;
            }
            else
            {
                vy -= gravity * dt;
            }
            cc.Move((planar + Vector3.up * vy) * dt);

            if (wish.sqrMagnitude > 0.01f)
            {
                Quaternion look = Quaternion.LookRotation(wish, Vector3.up);
                transform.rotation = Quaternion.Slerp(transform.rotation, look, Mathf.Clamp01(turnSpeed * dt));
            }
            if (transform.position.y < -30f)
                Respawn();
        }
    }
}
