using System.Reflection;
using System.Windows;

namespace FadedStreamz.App;

/// <summary>The About box: logo, name and version. Opened from the header wordmark or with F1.</summary>
public partial class AboutWindow : Window
{
    public AboutWindow()
    {
        InitializeComponent();
        var version = Assembly.GetEntryAssembly()?.GetName().Version;
        VersionText.Text = version is null ? "" : $"Version {version.Major}.{version.Minor}.{version.Build}";
    }

    private void Close_Click(object sender, RoutedEventArgs e) => Close();
}
