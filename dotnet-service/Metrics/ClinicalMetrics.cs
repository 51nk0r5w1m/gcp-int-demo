using System.Diagnostics.Metrics;

namespace ClinicalNotesApi.Metrics;

public class ClinicalMetrics
{
    public const string MeterName = "ClinicalNotesApi";
    
    private readonly Counter<long> _notesProcessed;
    private readonly Counter<long> _notesFailedValidation;
    private readonly Histogram<double> _processingDuration;
    private readonly ObservableGauge<int> _pendingNotes;
    
    private int _pendingNotesCount = 0;

    public ClinicalMetrics(IMeterFactory meterFactory)
    {
        var meter = meterFactory.Create(MeterName);

        _notesProcessed = meter.CreateCounter<long>(
            "clinical_notes_processed_total",
            unit: "notes",
            description: "Total number of clinical notes successfully processed");

        _notesFailedValidation = meter.CreateCounter<long>(
            "clinical_notes_validation_failed_total",
            unit: "notes",
            description: "Total number of clinical notes that failed validation");

        _processingDuration = meter.CreateHistogram<double>(
            "clinical_notes_processing_duration_seconds",
            unit: "seconds",
            description: "Duration of clinical note processing");

        _pendingNotes = meter.CreateObservableGauge(
            "clinical_notes_pending",
            () => _pendingNotesCount,
            unit: "notes",
            description: "Number of clinical notes pending processing");
    }

    public void RecordNoteProcessed(string noteType, string source)
    {
        _notesProcessed.Add(1, 
            new KeyValuePair<string, object?>("note_type", noteType),
            new KeyValuePair<string, object?>("source", source));
    }

    public void RecordValidationFailure(string noteType, string reason)
    {
        _notesFailedValidation.Add(1,
            new KeyValuePair<string, object?>("note_type", noteType),
            new KeyValuePair<string, object?>("failure_reason", reason));
    }

    public void RecordProcessingDuration(double durationSeconds, string noteType)
    {
        _processingDuration.Record(durationSeconds,
            new KeyValuePair<string, object?>("note_type", noteType));
    }

    public void SetPendingNotes(int count)
    {
        Interlocked.Exchange(ref _pendingNotesCount, count);
    }
}
