using System.Diagnostics;
using System.Linq;
using Microsoft.AspNetCore.Mvc;
using ClinicalNotesApi.Metrics;
using ClinicalNotesApi.Models;

namespace ClinicalNotesApi.Controllers;

[ApiController]
[Route("api/[controller]")]
public class ClinicalNotesController : ControllerBase
{
    private readonly ClinicalMetrics _metrics;
    private readonly ILogger<ClinicalNotesController> _logger;

    public ClinicalNotesController(ClinicalMetrics metrics, ILogger<ClinicalNotesController> logger)
    {
        _metrics = metrics;
        _logger = logger;
    }

    [HttpPost]
    [ProducesResponseType(typeof(ClinicalNoteResponse), StatusCodes.Status201Created)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    public async Task<IActionResult> ProcessNote([FromBody] ClinicalNoteRequest request)
    {
        var stopwatch = Stopwatch.StartNew();

        try
        {
            // Validate the clinical note
            if (!ValidateNote(request, out var validationError))
            {
                _metrics.RecordValidationFailure(request.NoteType, validationError);
                return BadRequest(new { error = validationError });
            }

            // Simulate processing (in production, this would involve NLP, storage, etc.)
            await Task.Delay(Random.Shared.Next(50, 200));

            stopwatch.Stop();
            
            _metrics.RecordNoteProcessed(request.NoteType, request.Source);
            _metrics.RecordProcessingDuration(stopwatch.Elapsed.TotalSeconds, request.NoteType);

            var sanitizedNoteType = request.NoteType?
                .Replace("\r", string.Empty)
                .Replace("\n", string.Empty);

            _logger.LogInformation(
                "Processed clinical note {NoteId} of type {NoteType} in {Duration}ms",
                request.NoteId, sanitizedNoteType, stopwatch.ElapsedMilliseconds);

            return CreatedAtAction(
                nameof(GetNote),
                new { id = request.NoteId },
                new ClinicalNoteResponse
                {
                    NoteId = request.NoteId,
                    Status = "Processed",
                    ProcessedAt = DateTime.UtcNow
                });
        }
        catch (Exception ex)
        {
            var sanitizedNoteId = request.NoteId?.Replace("\r", string.Empty).Replace("\n", string.Empty);
            _logger.LogError(ex, "Failed to process clinical note {NoteId}", sanitizedNoteId);
            throw;
        }
    }

    [HttpGet("{id}")]
    [ProducesResponseType(typeof(ClinicalNoteResponse), StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public IActionResult GetNote(string id)
    {
        // In production, this would retrieve from database
        return Ok(new ClinicalNoteResponse
        {
            NoteId = id,
            Status = "Retrieved",
            ProcessedAt = DateTime.UtcNow
        });
    }

    [HttpGet("health")]
    public IActionResult HealthCheck()
    {
        return Ok(new { status = "healthy", timestamp = DateTime.UtcNow });
    }

    private bool ValidateNote(ClinicalNoteRequest request, out string error)
    {
        error = string.Empty;

        if (string.IsNullOrWhiteSpace(request.NoteId))
        {
            error = "NoteId is required";
            return false;
        }

        if (string.IsNullOrWhiteSpace(request.Content))
        {
            error = "Content is required";
            return false;
        }

        if (string.IsNullOrWhiteSpace(request.NoteType))
        {
            error = "NoteType is required";
            return false;
        }

        var validNoteTypes = new[] { "progress", "discharge", "consultation", "procedure", "radiology" };
        if (!validNoteTypes.Contains(request.NoteType.ToLower()))
        {
            error = $"Invalid NoteType. Must be one of: {string.Join(", ", validNoteTypes)}";
            return false;
        }

        return true;
    }
}
