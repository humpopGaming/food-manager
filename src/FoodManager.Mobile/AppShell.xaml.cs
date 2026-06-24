namespace FoodManager.Mobile;

public partial class AppShell : Shell
{
    public AppShell()
    {
        InitializeComponent();

        Routing.RegisterRoute("AddEditItem",         typeof(Views.AddEditItemPage));
        Routing.RegisterRoute("CategoryManagement",  typeof(Views.CategoryManagementPage));
        Routing.RegisterRoute("SettingDetail",       typeof(Views.SettingDetailPage));
    }
}
