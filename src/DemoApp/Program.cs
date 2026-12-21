using System.Reflection;
using Microsoft.Win32;

// Reports what the installer put on this machine, so each install, upgrade
// and uninstall step has a visible result.

// --- Version and location ---------------------------------------------------
// Built from the same $(Version) the MSI uses as ProductVersion.
var version = Assembly.GetExecutingAssembly()
    .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;

Console.WriteLine($"WiX Installer Demo {version}");
Console.WriteLine($"Running from: {AppContext.BaseDirectory}");

// --- Main MSI registry values -----------------------------------------------
// Version and InstallDir come from Files.wxs, VBScriptMessage and CSharpMessage
// from the custom actions in VBScriptAction.wxs and CSharpAction.wxs.
// The key is removed on uninstall.
Console.WriteLine();
Console.WriteLine(@"Registry (HKLM\Software\WixInstallerDemo):");
using (var key = Registry.LocalMachine.OpenSubKey(@"Software\WixInstallerDemo"))
{
    if (key is null)
        Console.WriteLine("  (not found: the app was not installed by the MSI)");
    else
        // List every value so new ones added to the installer show up here.
        foreach (var name in key.GetValueNames())
            Console.WriteLine($"  {name} = {key.GetValue(name)}");
}

// --- Shared Components MSI registry values ----------------------------------
// A separate MSI that only the bundle (Install-WixInstallerDemo-<version>.exe) installs, before the main MSI.
Console.WriteLine();
Console.WriteLine("Shared components (separate MSI):");
using (var key = Registry.LocalMachine.OpenSubKey(@"Software\WixInstallerDemoShared"))
{
    Console.WriteLine(key is null
        ? "  (not installed: only the Install-WixInstallerDemo bundle installs them, which demo.ps1 does in Part 2)"
        : $"  version {key.GetValue("Version")} in {key.GetValue("InstallDir")}");
}

// --- Versioned content files ------------------------------------------------
// Each version ships different files (content\<Version>\ in DemoApp.csproj),
// so an upgrade visibly adds, removes and replaces them.
Console.WriteLine();
Console.WriteLine("Content files:");
var content = Path.Combine(AppContext.BaseDirectory, "content");
if (Directory.Exists(content))
{
    foreach (var file in Directory.GetFiles(content).Order())
        Console.WriteLine($"  {Path.GetFileName(file)}: {File.ReadAllText(file).Trim()}");
}
else
{
    Console.WriteLine("  (none)");
}

// The Start Menu shortcut passes --pause so the window stays open.
if (args.Contains("--pause"))
{
    Console.WriteLine();
    Console.Write("Press Enter to close...");
    Console.ReadLine();
}
