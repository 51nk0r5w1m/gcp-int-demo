using ClinicalNotesApi.Services;
using ClinicalNotesApi.Metrics;
using OpenTelemetry.Metrics;

var builder = WebApplication.CreateBuilder(args);

// Add services
builder.Services.AddControllers();
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen(c =>
{
    c.SwaggerDoc("v1", new() { Title = "Clinical Notes API", Version = "v1" });
});

// Register application services
builder.Services.AddSingleton<ISecretManagerService, SecretManagerService>();
builder.Services.AddSingleton<ClinicalMetrics>();

// Configure OpenTelemetry Metrics
builder.Services.AddOpenTelemetry()
    .WithMetrics(metrics =>
    {
        metrics
            .AddAspNetCoreInstrumentation()
            .AddMeter(ClinicalMetrics.MeterName)
            .AddPrometheusExporter();
    });

// Health checks
builder.Services.AddHealthChecks();

var app = builder.Build();

// Configure pipeline
if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}

app.UseRouting();
app.UseAuthorization();

// Prometheus metrics endpoint for GMP scraping
app.UseOpenTelemetryPrometheusScrapingEndpoint();

// Health check endpoints
app.MapHealthChecks("/health");
app.MapHealthChecks("/ready");

app.MapControllers();

app.Run();
