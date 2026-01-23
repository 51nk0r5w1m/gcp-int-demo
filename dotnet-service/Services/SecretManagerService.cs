using Google.Cloud.SecretManager.V1;

namespace ClinicalNotesApi.Services;

public interface ISecretManagerService
{
    Task<string> GetSecretAsync(string secretId, string version = "latest");
}

public class SecretManagerService : ISecretManagerService
{
    private readonly SecretManagerServiceClient _client;
    private readonly string _projectId;
    private readonly ILogger<SecretManagerService> _logger;

    public SecretManagerService(IConfiguration configuration, ILogger<SecretManagerService> logger)
    {
        _client = SecretManagerServiceClient.Create();
        _projectId = configuration["GCP:ProjectId"] 
            ?? Environment.GetEnvironmentVariable("PROJECT_ID") 
            ?? throw new InvalidOperationException("Project ID not configured");
        _logger = logger;
    }

    public async Task<string> GetSecretAsync(string secretId, string version = "latest")
    {
        try
        {
            var secretVersionName = new SecretVersionName(_projectId, secretId, version);
            var response = await _client.AccessSecretVersionAsync(secretVersionName);
            
            _logger.LogInformation("Successfully accessed secret {SecretId}", secretId);
            
            return response.Payload.Data.ToStringUtf8();
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to access secret {SecretId}", secretId);
            throw;
        }
    }
}
