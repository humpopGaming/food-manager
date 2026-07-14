namespace FoodManager.Mobile.Behaviors;

/// <summary>
/// Attached to a drag-handle element inside a CollectionView row. On Android, the
/// parent RecyclerView claims the vertical touch stream for scrolling before a
/// nested PanGestureRecognizer ever sees a movement event, so the recognizer never
/// fires — a well-documented MAUI/Android gesture-arbitration limitation. This tells
/// the parent not to intercept touches while the finger is down on the handle.
/// </summary>
public class TouchLockScrollBehavior : Behavior<VisualElement>
{
    protected override void OnAttachedTo(VisualElement bindable)
    {
        base.OnAttachedTo(bindable);
        bindable.HandlerChanged += OnHandlerChanged;
    }

    protected override void OnDetachingFrom(VisualElement bindable)
    {
        bindable.HandlerChanged -= OnHandlerChanged;
        base.OnDetachingFrom(bindable);
    }

    private static void OnHandlerChanged(object? sender, EventArgs e)
    {
        System.Diagnostics.Debug.WriteLine("[DragDebug] TouchLockScrollBehavior.OnHandlerChanged fired");
#if ANDROID
        if (sender is not VisualElement element)
        {
            System.Diagnostics.Debug.WriteLine("[DragDebug] TouchLock abort: sender is not VisualElement");
            return;
        }
        if (element.Handler?.PlatformView is not Android.Views.View nativeView)
        {
            System.Diagnostics.Debug.WriteLine("[DragDebug] TouchLock abort: no native Android.Views.View handler yet");
            return;
        }

        System.Diagnostics.Debug.WriteLine("[DragDebug] TouchLock attached to native view");
        nativeView.Touch -= OnNativeTouch;
        nativeView.Touch += OnNativeTouch;
#else
        System.Diagnostics.Debug.WriteLine("[DragDebug] TouchLock: not running on ANDROID, behavior is a no-op on this platform");
#endif
    }

#if ANDROID
    private static void OnNativeTouch(object? sender, Android.Views.View.TouchEventArgs args)
    {
        if (sender is not Android.Views.View nativeView) return;

        System.Diagnostics.Debug.WriteLine($"[DragDebug] Native touch action={args.Event?.Action}");

        switch (args.Event?.Action)
        {
            case Android.Views.MotionEventActions.Down:
                nativeView.Parent?.RequestDisallowInterceptTouchEvent(true);
                break;
            case Android.Views.MotionEventActions.Up:
            case Android.Views.MotionEventActions.Cancel:
                nativeView.Parent?.RequestDisallowInterceptTouchEvent(false);
                break;
        }

        // Must return true (handled) on Down, or Android stops delivering Move/Up
        // events to this view for the rest of the gesture entirely.
        args.Handled = true;
    }
#endif
}
