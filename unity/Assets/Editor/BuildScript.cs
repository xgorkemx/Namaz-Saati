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
            AssetDatabase.Refresh();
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
