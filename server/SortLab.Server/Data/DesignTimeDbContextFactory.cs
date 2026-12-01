using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Design;

namespace SortLab.Server.Data;

/// <summary>
/// Used only by `dotnet ef`: migrations are generated for PostgreSQL (the production database).
/// SQLite dev/test databases are created directly from the model with EnsureCreated.
/// </summary>
public sealed class DesignTimeDbContextFactory : IDesignTimeDbContextFactory<SortLabDbContext>
{
    public SortLabDbContext CreateDbContext(string[] args)
    {
        var cs = Environment.GetEnvironmentVariable("SORTLAB_MIGRATIONS_CONNECTION")
                 ?? "Host=localhost;Database=sortlab;Username=sortlab;Password=sortlab";
        return new SortLabDbContext(new DbContextOptionsBuilder<SortLabDbContext>().UseNpgsql(cs).Options);
    }
}
