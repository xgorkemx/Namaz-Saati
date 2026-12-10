using UnityEngine;
using UnityEngine.Animations;
using UnityEngine.Playables;

namespace PortSolano
{
    /// Drives a humanoid model with clips of the Universal Animation Library
    /// through a playable graph (no animator controller asset): idle / walk /
    /// jog / sprint blended by speed, and a jump loop while airborne.
    public class CharacterAnimator : MonoBehaviour
    {
        static readonly string[] Locomotion = { "Idle_Loop", "Walk_Loop", "Jog_Fwd_Loop", "Sprint_Loop" };
        // speeds (m/s) at which each clip plays at its natural pace
        static readonly float[] Speeds = { 0f, 1.5f, 4.2f, 6.8f };
        const string AirClip = "Jump_Loop";
        const string DriveClip = "Driving_Loop";
        const int Air = 4;
        const int Drive = 5;

        public PlayerController player;
        public bool Ready { get; private set; }
        public string Missing = "";

        PlayableGraph graph;
        AnimationMixerPlayable mixer;
        readonly AnimationClipPlayable[] plays = new AnimationClipPlayable[6];
        readonly float[] lengths = new float[6];
        readonly float[] weights = new float[6];
        bool hasDrive;
        float driveTime;
        float driveBlend;
        float idleTime;
        float airTime;
        float phase;
        float airBlend;
        float airborne;

        static AnimationClip Find(AnimationClip[] clips, string name)
        {
            foreach (AnimationClip c in clips)
            {
                if (c != null && c.name == name)
                    return c;
            }
            return null;
        }

        public void Setup(Animator animator, AnimationClip[] clips)
        {
            animator.applyRootMotion = false;
            animator.cullingMode = AnimatorCullingMode.AlwaysAnimate;
            graph = PlayableGraph.Create("Character");
            graph.SetTimeUpdateMode(DirectorUpdateMode.GameTime);
            mixer = AnimationMixerPlayable.Create(graph, 6);
            AnimationClip driveClip = Find(clips, DriveClip);
            if (driveClip != null)
            {
                plays[Drive] = AnimationClipPlayable.Create(graph, driveClip);
                plays[Drive].SetApplyFootIK(false);
                plays[Drive].SetSpeed(0.0);
                lengths[Drive] = Mathf.Max(0.05f, driveClip.length);
                graph.Connect(plays[Drive], 0, mixer, Drive);
                hasDrive = true;
            }
            for (int i = 0; i < 5; i++)
            {
                string name = i < 4 ? Locomotion[i] : AirClip;
                AnimationClip clip = Find(clips, name);
                if (clip == null)
                {
                    Missing += name + " ";
                    continue;
                }
                plays[i] = AnimationClipPlayable.Create(graph, clip);
                plays[i].SetApplyFootIK(false);
                plays[i].SetSpeed(0.0);
                lengths[i] = Mathf.Max(0.05f, clip.length);
                graph.Connect(plays[i], 0, mixer, i);
            }
            if (Missing != "")
            {
                graph.Destroy();
                return;
            }
            mixer.SetInputWeight(0, 1f);
            AnimationPlayableOutput output = AnimationPlayableOutput.Create(graph, "Character", animator);
            output.SetSourcePlayable(mixer);
            graph.Play();
            Ready = true;
        }

        void Update()
        {
            if (!Ready || player == null)
                return;
            float dt = Time.deltaTime;
            float speed = player.PlanarSpeed;
            // 1D blend of the locomotion clips by speed
            for (int i = 0; i < 4; i++)
                weights[i] = 0f;
            int hi = 1;
            while (hi < 3 && speed > Speeds[hi])
                hi++;
            int lo = hi - 1;
            float t = Mathf.Clamp01((speed - Speeds[lo]) / (Speeds[hi] - Speeds[lo]));
            weights[lo] = 1f - t;
            weights[hi] = t;

            // the moving clips share one cycle phase so their feet stay in step
            float natural = 0f, rate = 0f, moving = 0f;
            for (int i = 1; i < 4; i++)
            {
                natural += weights[i] * Speeds[i];
                rate += weights[i] / lengths[i];
                moving += weights[i];
            }
            if (moving > 1e-3f)
            {
                natural /= moving;
                rate /= moving;
                float pace = Mathf.Clamp(speed / Mathf.Max(0.1f, natural), 0.6f, 1.5f);
                phase = Mathf.Repeat(phase + dt * rate * pace, 1f);
            }
            idleTime = Mathf.Repeat(idleTime + dt, lengths[0]);
            airTime = Mathf.Repeat(airTime + dt, lengths[Air]);

            // short hops over kerbs do not count as falling
            airborne = player.Grounded ? 0f : airborne + dt;
            airBlend = Mathf.MoveTowards(airBlend, airborne > 0.12f ? 1f : 0f, dt / 0.15f);

            plays[0].SetTime(idleTime);
            for (int i = 1; i < 4; i++)
                plays[i].SetTime(phase * lengths[i]);
            plays[Air].SetTime(airTime);
            // seated at the wheel
            bool driving = hasDrive && player.Driving;
            driveBlend = Mathf.MoveTowards(driveBlend, driving ? 1f : 0f, dt / 0.2f);
            if (driving)
                airBlend = 0f;
            float body = 1f - driveBlend;
            for (int i = 0; i < 4; i++)
                mixer.SetInputWeight(i, weights[i] * (1f - airBlend) * body);
            mixer.SetInputWeight(Air, airBlend * body);
            if (hasDrive)
            {
                driveTime = Mathf.Repeat(driveTime + dt, lengths[Drive]);
                plays[Drive].SetTime(driveTime);
                mixer.SetInputWeight(Drive, driveBlend);
            }
        }

        void OnDestroy()
        {
            if (graph.IsValid())
                graph.Destroy();
        }
    }
}
