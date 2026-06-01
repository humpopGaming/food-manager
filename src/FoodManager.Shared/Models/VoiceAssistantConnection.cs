namespace FoodManager.Shared.Models;

public enum AssistantType
{
    Alexa,
    GoogleHome
}

public class VoiceAssistantConnection
{
    public Guid Id { get; set; }
    public AssistantType AssistantType { get; set; }
    public bool IsLinked { get; set; }
    public DateTimeOffset? LastSyncedAt { get; set; }
    public DateTimeOffset? LinkedAt { get; set; }
}
