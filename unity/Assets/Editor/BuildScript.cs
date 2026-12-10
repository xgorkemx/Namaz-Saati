using System;
using System.IO;
using UnityEditor;
using UnityEditor.Build;
using UnityEditor.Build.Reporting;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace PortSolano.EditorTools
{
    /// Builds the Windows player without any hand-made scene: the scene is
    /// created here and the game builds itself from code at run time
    /// (Assets/Scripts/Game.cs). CI entry point: BuildWindows.
    public static class BuildScript
    {
        const string ScenePath = "Assets/Scenes/Main.unity";
        static readonly string[] RegionFiles = { "istanbul_beyoglu.json" };
        // repository path -> file name under Assets/Resources/Imported
        static readonly string[][] Models =
        {
            new[] { "assets/models/buildings/facade_kit.glb", "facade_kit.glb" },
            new[] { "assets/characters/solano_female/solano_female.glb", "character/solano_female.glb" },
            new[] { "assets/animations/universal_animation_library/UAL1_Standard.glb", "anim/UAL1_Standard.glb" },
            new[] { "assets/vehicles/solano/aurora_gt.glb", "vehicles/aurora_gt.glb" },
            new[] { "assets/vehicles/solano/terra_ev.glb", "vehicles/terra_ev.glb" },
            new[] { "assets/vehicles/solano/vento_r.glb", "vehicles/vento_r.glb" },
            new[] { "assets/vegetation/quaternius_nature/CommonTree_1.gltf", "nature/CommonTree_1.gltf" },
            new[] { "assets/vegetation/quaternius_nature/CommonTree_1.bin", "nature/CommonTree_1.bin" },
            new[] { "assets/vegetation/quaternius_nature/CommonTree_2.gltf", "nature/CommonTree_2.gltf" },
            new[] { "assets/vegetation/quaternius_nature/CommonTree_2.bin", "nature/CommonTree_2.bin" },
            new[] { "assets/vegetation/quaternius_nature/CommonTree_3.gltf", "nature/CommonTree_3.gltf" },
            new[] { "assets/vegetation/quaternius_nature/CommonTree_3.bin", "nature/CommonTree_3.bin" },
            new[] { "assets/vegetation/quaternius_nature/CommonTree_5.gltf", "nature/CommonTree_5.gltf" },
            new[] { "assets/vegetation/quaternius_nature/CommonTree_5.bin", "nature/CommonTree_5.bin" },
            new[] { "assets/vegetation/quaternius_nature/Bark_NormalTree.png", "nature/Bark_NormalTree.png" },
            new[] { "assets/vegetation/quaternius_nature/Bark_NormalTree_Normal.png", "nature/Bark_NormalTree_Normal.png" },
            new[] { "assets/vegetation/quaternius_nature/Leaves_NormalTree_C.png", "nature/Leaves_NormalTree_C.png" },
            new[] { "assets/props/polyhaven/street_lamp_01/street_lamp_01_1k.gltf", "street_lamp_01/street_lamp_01_1k.gltf" },
            new[] { "assets/props/polyhaven/street_lamp_01/street_lamp_01.bin", "street_lamp_01/street_lamp_01.bin" },
            new[] { "assets/props/polyhaven/street_lamp_01/textures/street_lamp_01_diff_1k.jpg", "street_lamp_01/textures/street_lamp_01_diff_1k.jpg" },
            new[] { "assets/props/polyhaven/street_lamp_01/textures/street_lamp_01_nor_gl_1k.jpg", "street_lamp_01/textures/street_lamp_01_nor_gl_1k.jpg" },
            new[] { "assets/props/polyhaven/street_lamp_01/textures/street_lamp_01_arm_1k.jpg", "street_lamp_01/textures/street_lamp_01_arm_1k.jpg" },
        };

        static string ProjectRoot
        {
            get { return Path.GetFullPath(Path.Combine(Application.dataPath, "..")); }
        }

        static string RepoRoot
        {
            get { return Path.GetFullPath(Path.Combine(Application.dataPath, "..", "..")); }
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

        /// Copies the region data of the repository into StreamingAssets.
        [MenuItem("Port Solano/Bolge verisini kopyala")]
        public static void CopyData()
        {
            string src = Path.Combine(RepoRoot, "data", "regions");
            string dst = Path.Combine(Application.dataPath, "StreamingAssets", "regions");
            Directory.CreateDirectory(dst);
            foreach (string file in RegionFiles)
            {
                string from = Path.Combine(src, file);
                if (!File.Exists(from))
                    throw new FileNotFoundException("Region data not found: " + from);
                File.Copy(from, Path.Combine(dst, file), true);
                Debug.Log("[PortSolano] copied " + from);
            }
            // vehicle definitions, parsed at run time (VehicleSpec.cs)
            string vsrc = Path.Combine(RepoRoot, "data", "vehicles");
            string vdst = Path.Combine(Application.dataPath, "StreamingAssets", "vehicles");
            Directory.CreateDirectory(vdst);
            foreach (string file in Directory.GetFiles(vsrc, "*.tres"))
                File.Copy(file, Path.Combine(vdst, Path.GetFileName(file)), true);
            // models imported by glTFast, loaded with Resources.Load at run time
            string imported = Path.Combine(Application.dataPath, "Resources", "Imported");
            Directory.CreateDirectory(imported);
            foreach (string[] model in Models)
            {
                string from = Path.Combine(RepoRoot, model[0]);
                if (!File.Exists(from))
                    throw new FileNotFoundException("Model not found: " + from);
                string to = Path.Combine(imported, model[1]);
                Directory.CreateDirectory(Path.GetDirectoryName(to));
                File.Copy(from, to, true);
            }
            AssetDatabase.Refresh();
            CreateMaterials();
        }

        /// Materials that must exist as assets so their shader variants
        /// (GPU instancing) are kept in the player build.
        static void CreateMaterials()
        {
            const string path = "Assets/Resources/Imported/KitMaterial.mat";
            Shader shader = AssetDatabase.LoadAssetAtPath<Shader>("Assets/Resources/Shaders/FacadeKit.shader");
            if (shader == null)
                throw new InvalidOperationException("FacadeKit.shader not found");
            AssetDatabase.DeleteAsset(path);
            var mat = new Material(shader);
            mat.enableInstancing = true;
            AssetDatabase.CreateAsset(mat, path);
            // car glass and lamp lenses: Standard shader in its transparent mode
            Transparent("CarGlass", new Color(0.10f, 0.12f, 0.13f, 0.45f), 0.95f, 0.1f);
            Transparent("CarLens", new Color(0.90f, 0.93f, 0.96f, 0.16f), 0.95f, 0f);
            Transparent("CarTailLens", new Color(0.55f, 0.02f, 0.02f, 0.55f), 0.93f, 0f);
            AssetDatabase.SaveAssets();
        }

        static void Transparent(string name, Color colour, float smoothness, float metallic)
        {
            string path = "Assets/Resources/Imported/" + name + ".mat";
            AssetDatabase.DeleteAsset(path);
            var m = new Material(Shader.Find("Standard"));
            m.color = colour;
            m.SetFloat("_Glossiness", smoothness);
            m.SetFloat("_Metallic", metallic);
            m.SetFloat("_Mode", 3f);
            m.SetOverrideTag("RenderType", "Transparent");
            m.SetInt("_SrcBlend", (int)UnityEngine.Rendering.BlendMode.One);
            m.SetInt("_DstBlend", (int)UnityEngine.Rendering.BlendMode.OneMinusSrcAlpha);
            m.SetInt("_ZWrite", 0);
            m.DisableKeyword("_ALPHATEST_ON");
            m.DisableKeyword("_ALPHABLEND_ON");
            m.EnableKeyword("_ALPHAPREMULTIPLY_ON");
            m.renderQueue = (int)UnityEngine.Rendering.RenderQueue.Transparent;
            AssetDatabase.CreateAsset(m, path);
        }

        static void PrepareScene()
        {
            Scene scene = EditorSceneManager.NewScene(NewSceneSetup.DefaultGameObjects, NewSceneMode.Single);
            // Fog is switched on in the saved scene so its shader variants are kept in the build.
            RenderSettings.fog = true;
            RenderSettings.fogMode = FogMode.ExponentialSquared;
            RenderSettings.fogDensity = 0.00075f;
            RenderSettings.fogColor = new Color(0.69f, 0.76f, 0.83f);
            Directory.CreateDirectory(Path.Combine(Application.dataPath, "Scenes"));
            if (!EditorSceneManager.SaveScene(scene, ScenePath))
                throw new InvalidOperationException("Could not save " + ScenePath);
            EditorBuildSettings.scenes = new[] { new EditorBuildSettingsScene(ScenePath, true) };
        }

        static void ApplyPlayerSettings()
        {
            PlayerSettings.companyName = "Port Solano";
            PlayerSettings.productName = "Port Solano";
            PlayerSettings.colorSpace = ColorSpace.Linear;
            PlayerSettings.fullScreenMode = FullScreenMode.FullScreenWindow;
            PlayerSettings.resizableWindow = true;
            PlayerSettings.SetScriptingBackend(NamedBuildTarget.Standalone, ScriptingImplementation.Mono2x);
        }

        static void Build(string output, BuildTarget target = BuildTarget.StandaloneWindows64)
        {
            if (target == BuildTarget.StandaloneWindows64 && !output.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
                output = Path.Combine(output, "PortSolano.exe");
            Directory.CreateDirectory(Path.GetDirectoryName(output));
            CopyData();
            ApplyPlayerSettings();
            PrepareScene();
            var options = new BuildPlayerOptions
            {
                scenes = new[] { ScenePath },
                locationPathName = output,
                target = target,
                targetGroup = BuildTargetGroup.Standalone,
                options = BuildOptions.None,
            };
            BuildReport report = BuildPipeline.BuildPlayer(options);
            BuildSummary summary = report.summary;
            Debug.Log(string.Format("[PortSolano] build {0}: {1} errors, {2} warnings, {3:F1} MB -> {4}",
                summary.result, summary.totalErrors, summary.totalWarnings, summary.totalSize / 1048576f, output));
            if (summary.result != BuildResult.Succeeded)
                throw new InvalidOperationException("Build failed: " + summary.result);
        }

        [MenuItem("Port Solano/Windows icin derle")]
        public static void BuildWindowsMenu()
        {
            Build(Path.Combine(RepoRoot, "build", "StandaloneWindows64", "PortSolano.exe"));
        }

        /// Linux player used for the automated screenshot test (--shots).
        public static void BuildLinux()
        {
            try
            {
                string output = Arg("-customBuildPath");
                if (string.IsNullOrEmpty(output))
                    output = Path.Combine(RepoRoot, "build", "StandaloneLinux64", "PortSolano.x86_64");
                Build(output, BuildTarget.StandaloneLinux64);
            }
            catch (Exception e)
            {
                Debug.LogError("[PortSolano] " + e);
                if (Application.isBatchMode)
                    EditorApplication.Exit(1);
                throw;
            }
            if (Application.isBatchMode)
                EditorApplication.Exit(0);
        }

        /// Command line / CI: -executeMethod PortSolano.EditorTools.BuildScript.BuildWindows
        /// [-customBuildPath <path to PortSolano.exe>]
        public static void BuildWindows()
        {
            try
            {
                string output = Arg("-customBuildPath");
                if (string.IsNullOrEmpty(output))
                    output = Path.Combine(RepoRoot, "build", "StandaloneWindows64", "PortSolano.exe");
                else if (!Path.IsPathRooted(output))
                    output = Path.GetFullPath(Path.Combine(ProjectRoot, output));
                Build(output);
            }
            catch (Exception e)
            {
                Debug.LogError("[PortSolano] " + e);
                if (Application.isBatchMode)
                    EditorApplication.Exit(1);
                throw;
            }
            if (Application.isBatchMode)
                EditorApplication.Exit(0);
        }
    }
}
