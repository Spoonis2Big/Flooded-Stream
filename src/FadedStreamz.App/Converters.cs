using System.Collections;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;

namespace FadedStreamz.App;

/// <summary>
/// Visible when the value "has something": non-null, a non-empty string, a non-empty list, or true.
/// Pass "invert" as the parameter to flip.
/// </summary>
public sealed class NullToVisibilityConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
    {
        var hasValue = value switch
        {
            null => false,
            bool b => b,
            string s => !string.IsNullOrWhiteSpace(s),
            ICollection c => c.Count > 0,
            _ => true,
        };
        if (parameter as string == "invert") hasValue = !hasValue;
        return hasValue ? Visibility.Visible : Visibility.Collapsed;
    }

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture) =>
        throw new NotSupportedException();
}

/// <summary>
/// Loads a remote image scaled down to the pixel width given as the parameter, so a grid of
/// thousands of posters doesn't hold full-size images in memory. Bad URLs just show nothing.
/// </summary>
public sealed class ImageUrlConverter : IValueConverter
{
    public object? Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
    {
        if (value is not string url || !Uri.TryCreate(url, UriKind.Absolute, out var uri)) return null;
        try
        {
            var image = new System.Windows.Media.Imaging.BitmapImage();
            image.BeginInit();
            image.UriSource = uri;
            image.CacheOption = System.Windows.Media.Imaging.BitmapCacheOption.OnLoad;
            image.CreateOptions = System.Windows.Media.Imaging.BitmapCreateOptions.IgnoreColorProfile;
            if (int.TryParse(parameter as string, out var width)) image.DecodePixelWidth = width;
            image.EndInit();
            return image;
        }
        catch (Exception)
        {
            return null;
        }
    }

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture) =>
        throw new NotSupportedException();
}

/// <summary>Adds the numeric parameter to a double (e.g. to centre a marker on a position).</summary>
public sealed class OffsetConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture) =>
        (value is double d ? d : 0) + double.Parse(parameter as string ?? "0", CultureInfo.InvariantCulture);

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture) =>
        throw new NotSupportedException();
}

/// <summary>Search results are cards, except the headings and remarks between them.</summary>
public sealed class SearchRowStyle : StyleSelector
{
    public Style? Row { get; set; }
    public Style? Note { get; set; }

    public override Style? SelectStyle(object item, DependencyObject container) => item is SearchNote ? Note : Row;
}
