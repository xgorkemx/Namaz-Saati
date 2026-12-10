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
        public const string Version = "Unity U0";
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

            player.testWish = player.transform.forward;
            float t = 0f;
            while (t < 4f) { t += Time.deltaTime; yield return null; }
            Vector3 p1 = player.transform.position;
            Debug.Log(string.Format("[PortSolano][test] walk 4s moved={0:F2} m (expected about {1:F1}) grounded={2}",
                Vector3.Distance(p0, p1), 4f * player.walkSpeed, player.Grounded));
            player.testSprint = true;
            t = 0f;
            while (t < 3f) { t += Time.deltaTime; yield return null; }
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
            };
            for (int i = 0; i < eyes.Length; i++)
            {
                cam.transform.position = eyes[i];
                cam.transform.LookAt(c + Vector3.up * 3f);
                yield return Shot(dir, "0" + (i + 3) + "_view");
            }
            Debug.Log(string.Format("[PortSolano][test] done fps={0:F1}", fps));
            Application.Quit();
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
            sun.intensity = 1.25f;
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
            var builder = new RegionBuilder(data, cityMat, waterMat, root.transform);
            builder.Build();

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

            player = pg.AddComponent<PlayerController>();
            player.cam = cam.transform;
            player.spawn = spawn;
            var orbit = cam.gameObject.GetComponent<OrbitCamera>();
            if (orbit == null)
                orbit = cam.gameObject.AddComponent<OrbitCamera>();
            orbit.target = pg.transform;
            orbit.yaw = yaw;

            watch.Stop();
            stats = string.Format("{0} bina · {1:N0} üçgen · yükleme {2:F1} sn (json {3:F1} sn)",
                builder.BuildingCount, builder.TriangleCount, watch.ElapsedMilliseconds / 1000f, parseMs / 1000f);
            status = "";
            Debug.Log("[PortSolano] " + regionName + ": " + stats);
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
