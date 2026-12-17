using System.Reflection;
using Microsoft.Win32;

// Prints what the installer put on this machine, so each install, upgrade
// and uninstall step has a visible result.
var version = Assembly.GetExecutingAssembly()
    .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;

Console.WriteLine($"WiX Installer Demo {version}");
Console.WriteLine($"Running from: {AppContext.BaseDirectory}");

Console.WriteLine();
Console.WriteLine(@"Registry (HKLM\Software\WixInstallerDemo):");
using (var key = Registry.LocalMachine.OpenSubKey(@"Software\WixInstallerDemo"))
{
    if (key is null)
        Console.WriteLine("  (not found: the app was not installed by the MSI)");
    else
        foreach (var name in key.GetValueNames())
            Console.WriteLine($"  {name} = {key.GetValue(name)}");
}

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
