using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        try
        {
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (string.IsNullOrWhiteSpace(local)) local = Path.GetTempPath();
            string appDir = Path.Combine(local, "StartupManagerPortable");
            Directory.CreateDirectory(appDir);

            string scriptPath = Path.Combine(appDir, "StartupManager.ps1");
            string iconPath = Path.Combine(appDir, "app.ico");
            ExtractResource("StartupManager.ps1", scriptPath);
            ExtractResource("app.ico", iconPath);

            string backupDir = Path.Combine(appDir, "backups");
            Directory.CreateDirectory(backupDir);
            Environment.SetEnvironmentVariable("STARTUP_MANAGER_DATA_DIR", backupDir,
                EnvironmentVariableTarget.Process);

            string windir = Environment.GetEnvironmentVariable("windir");
            if (string.IsNullOrWhiteSpace(windir)) windir = @"C:\Windows";
            string psExe = Path.Combine(windir, "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
            if (!File.Exists(psExe)) psExe = "powershell.exe";

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = psExe;
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + scriptPath + "\"";
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardError = true;
            psi.RedirectStandardOutput = true;

            Process process = Process.Start(psi);
            string error = process.StandardError.ReadToEnd();
            string output = process.StandardOutput.ReadToEnd();
            process.WaitForExit();

            if (process.ExitCode != 0 || !string.IsNullOrWhiteSpace(error))
            {
                MessageBox.Show("启动失败：\n" + error, "开机自启管理",
                    MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }
        catch (Exception ex)
        {
            MessageBox.Show("运行失败：\n" + ex.Message, "开机自启管理",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private static void ExtractResource(string name, string path)
    {
        using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        {
            if (stream == null) throw new Exception("缺少内嵌资源：" + name);
            using (FileStream file = new FileStream(path, FileMode.Create, FileAccess.Write))
            {
                stream.CopyTo(file);
            }
        }
    }
}
