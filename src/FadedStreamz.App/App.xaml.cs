using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Threading;

namespace FadedStreamz.App;

public partial class App : Application
{
    /// <summary>Where unexpected errors are written: %AppData%\Flooded Stream\error.log.</summary>
    private static readonly string ErrorLog = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Flooded Stream", "error.log");

    protected override void OnStartup(StartupEventArgs e)
    {
        // LibVLCSharp checks itself with Trace.Assert, and a failed assertion ends a .NET app on the spot. Log those instead.
        foreach (var listener in Trace.Listeners.OfType<DefaultTraceListener>()) listener.AssertUiEnabled = false;

        // An error nothing else caught: say so and keep going, rather than closing without a word.
        DispatcherUnhandledException += (_, args) =>
        {
            LogError(args.Exception);
            args.Handled = true;
            MessageBox.Show($"Something went wrong: {args.Exception.Message}\n\nDetails were saved to {ErrorLog}.",
                "Flooded Stream", MessageBoxButton.OK, MessageBoxImage.Warning);
        };
        AppDomain.CurrentDomain.UnhandledException += (_, args) => LogError(args.ExceptionObject);
        TaskScheduler.UnobservedTaskException += (_, args) =>
        {
            LogError(args.Exception);
            args.SetObserved();
        };

        // Loads the native libvlc binaries shipped by the VideoLAN.LibVLC.Windows package.
        LibVLCSharp.Shared.Core.Initialize();
        base.OnStartup(e);
    }

    private static void LogError(object error)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(ErrorLog)!);
            File.AppendAllText(ErrorLog, $"{DateTimeOffset.Now:u}  {error}{Environment.NewLine}{Environment.NewLine}");
        }
        catch (Exception)
        {
            // Nowhere to report it.
        }
    }
}
