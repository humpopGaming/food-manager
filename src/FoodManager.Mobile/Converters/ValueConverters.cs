using FoodManager.Mobile.ViewModels;
using FoodManager.Shared.Models;
using System.Globalization;

namespace FoodManager.Mobile.Converters;

/// <summary>Converts a drag-hover bool → a thicker divider height while a dragged item hovers over it.</summary>
public class BoolToDividerHeightConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? 6.0 : 3.0;

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts bool IsPurchased → muted text color when checked, primary text color otherwise.</summary>
public class BoolToTextColorConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? Application.Current!.Resources["TextMuted"] : Application.Current!.Resources["TextPrimary"];

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts bool IsPurchased → TextDecorations.Strikethrough or None.</summary>
public class BoolToStrikethroughConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? TextDecorations.Strikethrough : TextDecorations.None;

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>
/// MultiBinding converter: values[0] = IsPurchased, values[1] = IsStruck.
/// Checked always wins (TextMuted); struck-but-unchecked is a dimmer TextStruck;
/// otherwise full-brightness TextPrimary. TextDecorations.Strikethrough inherits the
/// label's TextColor in MAUI, so the green strike line for the struck-but-unchecked
/// state is drawn separately as an overlay BoxView rather than via TextDecorations.
/// </summary>
public class PurchasedStruckToTextColorConverter : IMultiValueConverter
{
    public object Convert(object[] values, Type targetType, object parameter, CultureInfo culture)
    {
        var isPurchased = values.Length > 0 && values[0] is true;
        var isStruck = values.Length > 1 && values[1] is true;

        if (isPurchased) return Application.Current!.Resources["TextMuted"];
        if (isStruck) return Application.Current!.Resources["TextStruck"];
        return Application.Current!.Resources["TextPrimary"];
    }

    public object[] ConvertBack(object value, Type[] targetTypes, object parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>True only when the item is struck-through but not yet checked off — drives the
/// green overlay strike-line, since checked items get their own (native) strikethrough.</summary>
public class StruckButNotPurchasedConverter : IMultiValueConverter
{
    public object Convert(object[] values, Type targetType, object parameter, CultureInfo culture)
        => values.Length > 1 && values[1] is true && values[0] is not true;

    public object[] ConvertBack(object value, Type[] targetTypes, object parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts bool IsPurchased → reduced opacity (0.5) or full opacity (1.0).</summary>
public class BoolToOpacityConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? 0.45 : 1.0;

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>
/// Converts null → false, non-null → true.
/// Useful for IsVisible="{Binding SomeNullableProperty, Converter={StaticResource NullToBoolConverter}}".
/// </summary>
public class NullToBoolConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is not null;

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>
/// MultiBinding converter: values[0] = current ShoppingItem, values[1] = VM.DropTargetItem.
/// Returns true when both are the same item, driving the between-item drop indicator line.
/// </summary>
public class IsDropTargetConverter : IMultiValueConverter
{
    public object Convert(object[] values, Type targetType, object parameter, CultureInfo culture)
        => values.Length == 2
           && values[0] is ShoppingItem item
           && values[1] is ShoppingItem target
           && item.Id == target.Id;

    public object[] ConvertBack(object value, Type[] targetTypes, object parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>
/// Converts bool to one of two strings split by '|'.
/// ConverterParameter="TrueText|FalseText"
/// </summary>
public class BoolToStringConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
    {
        var parts = (parameter?.ToString() ?? "|").Split('|');
        return value is true ? parts[0] : (parts.Length > 1 ? parts[1] : string.Empty);
    }

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts bool IsPurchased → filled checkbox background (Primary) or transparent.</summary>
public class BoolToCheckColorConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? Application.Current!.Resources["Primary"] : Colors.Transparent;

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts bool IsPurchased → checkbox stroke: Primary when checked, neutral grey outline otherwise.</summary>
public class BoolToCheckStrokeConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? Application.Current!.Resources["Primary"] : Application.Current!.Resources["TextSecondary"];

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts bool (has text to submit) → Primary when true, a dimmed disabled-green when false.</summary>
public class BoolToSubmitColorConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? Application.Current!.Resources["Primary"] : Application.Current!.Resources["AddDisabled"];

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts a category row's locked state → row background (slightly raised for the locked row).</summary>
public class LockedRowBackgroundConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? Application.Current!.Resources["SurfaceSunken"] : Application.Current!.Resources["AppBackground"];

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts a category row's locked state → text color (dimmed for the locked row).</summary>
public class LockedTextColorConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? Application.Current!.Resources["TextFaint"] : Application.Current!.Resources["White"];

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>MultiBinding converter: true if any of the bound values is non-null (and not an empty string).</summary>
public class AnyNotNullConverter : IMultiValueConverter
{
    public object Convert(object[] values, Type targetType, object parameter, CultureInfo culture)
        => values.Any(v => v is not null && v is not (string { Length: 0 }));

    public object[] ConvertBack(object value, Type[] targetTypes, object parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts an int → true when greater than zero.</summary>
public class IntGreaterThanZeroConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is int i && i > 0;

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts bool → Primary color when false, Transparent when true (i.e. the inverse of BoolToCheckColorConverter).</summary>
public class InvertedBoolToCheckColorConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? Colors.Transparent : Application.Current!.Resources["Primary"];

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Upper-cases a string for display (category names shown uppercase per the design).</summary>
public class UpperCaseConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => (value as string)?.ToUpperInvariant() ?? string.Empty;

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts a selected bool → Bold or None font attributes (selected settings option is bold).</summary>
public class BoolToFontAttributesConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? FontAttributes.Bold : FontAttributes.None;

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts a selected bool → bright text (selected) or muted grey (unselected) for settings options.</summary>
public class BoolToOptionTextColorConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? Application.Current!.Resources["TextPrimary"] : Application.Current!.Resources["TextSecondary"];

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}

/// <summary>Converts an expanded/collapsed bool into a chevron glyph.</summary>
public class ChevronConverter : IValueConverter
{
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
        => value is true ? "▲" : "▼";

    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}
