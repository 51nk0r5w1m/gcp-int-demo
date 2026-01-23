namespace ClinicalNotesApi.Models;

public class ClinicalNoteRequest
{
    public string NoteId { get; set; } = string.Empty;
    public string Content { get; set; } = string.Empty;
    public string NoteType { get; set; } = string.Empty;
    public string Source { get; set; } = string.Empty;
    public string PatientId { get; set; } = string.Empty;
    public DateTime EncounterDate { get; set; }
    public Dictionary<string, string>? Metadata { get; set; }
}

public class ClinicalNoteResponse
{
    public string NoteId { get; set; } = string.Empty;
    public string Status { get; set; } = string.Empty;
    public DateTime ProcessedAt { get; set; }
    public string? ErrorMessage { get; set; }
}
