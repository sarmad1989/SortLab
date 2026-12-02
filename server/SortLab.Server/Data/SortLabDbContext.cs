using System.Text;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;

namespace SortLab.Server.Data;

public sealed class SortLabDbContext(DbContextOptions<SortLabDbContext> options) : DbContext(options)
{
    public DbSet<Player> Players => Set<Player>();
    public DbSet<PlayerRefreshToken> RefreshTokens => Set<PlayerRefreshToken>();
    public DbSet<Match> Matches => Set<Match>();
    public DbSet<MatchPlayer> MatchPlayers => Set<MatchPlayer>();
    public DbSet<MatchEvent> MatchEvents => Set<MatchEvent>();
    public DbSet<PlayerStats> PlayerStats => Set<PlayerStats>();
    public DbSet<RewardTransaction> RewardTransactions => Set<RewardTransaction>();
    public DbSet<PlayerFriend> Friends => Set<PlayerFriend>();
    public DbSet<Tournament> Tournaments => Set<Tournament>();
    public DbSet<TournamentAttempt> TournamentAttempts => Set<TournamentAttempt>();
    public DbSet<PlayerReport> PlayerReports => Set<PlayerReport>();
    public DbSet<PlayerItem> PlayerItems => Set<PlayerItem>();
    public DbSet<PlayerMission> PlayerMissions => Set<PlayerMission>();
    public DbSet<PlayerAchievement> PlayerAchievements => Set<PlayerAchievement>();

    protected override void OnModelCreating(ModelBuilder b)
    {
        b.Entity<Player>(e =>
        {
            e.ToTable("players");
            e.Property(p => p.DisplayName).HasMaxLength(30);
            e.Property(p => p.AvatarId).HasMaxLength(50);
            e.Property(p => p.AccountType).HasMaxLength(20);
            e.Property(p => p.CountryCode).HasMaxLength(5);
            e.Property(p => p.Region).HasMaxLength(5);
            e.Property(p => p.FriendCode).HasMaxLength(12);
            e.Property(p => p.GoogleSubject).HasMaxLength(64);
            e.Property(p => p.Email).HasMaxLength(254);
            e.Property(p => p.EquippedBall).HasMaxLength(40);
            e.Property(p => p.EquippedTube).HasMaxLength(40);
            e.Property(p => p.EquippedBackground).HasMaxLength(40);
            e.HasIndex(p => p.FriendCode).IsUnique();
            e.HasIndex(p => p.GoogleSubject).IsUnique();
            e.HasOne(p => p.Stats).WithOne().HasForeignKey<PlayerStats>(s => s.PlayerId);
        });

        b.Entity<PlayerFriend>(e =>
        {
            e.ToTable("player_friends");
            e.Property(f => f.Status).HasMaxLength(20);
            e.HasIndex(f => new { f.RequesterId, f.AddresseeId }).IsUnique();
            e.HasIndex(f => f.AddresseeId);
            e.HasOne(f => f.Requester).WithMany().HasForeignKey(f => f.RequesterId).OnDelete(DeleteBehavior.Cascade);
            e.HasOne(f => f.Addressee).WithMany().HasForeignKey(f => f.AddresseeId).OnDelete(DeleteBehavior.Cascade);
        });

        b.Entity<PlayerItem>(e =>
        {
            e.ToTable("player_items");
            e.Property(i => i.ItemId).HasMaxLength(40);
            e.HasIndex(i => new { i.PlayerId, i.ItemId }).IsUnique();
            e.HasOne<Player>().WithMany().HasForeignKey(i => i.PlayerId).OnDelete(DeleteBehavior.Cascade);
        });

        b.Entity<PlayerMission>(e =>
        {
            e.ToTable("player_missions");
            e.Property(m => m.Code).HasMaxLength(30);
            e.HasIndex(m => new { m.PlayerId, m.Day, m.Code }).IsUnique();
            e.HasOne<Player>().WithMany().HasForeignKey(m => m.PlayerId).OnDelete(DeleteBehavior.Cascade);
        });

        b.Entity<PlayerAchievement>(e =>
        {
            e.ToTable("player_achievements");
            e.Property(a => a.Code).HasMaxLength(40);
            e.HasIndex(a => new { a.PlayerId, a.Code }).IsUnique();
            e.HasOne<Player>().WithMany().HasForeignKey(a => a.PlayerId).OnDelete(DeleteBehavior.Cascade);
        });

        b.Entity<PlayerReport>(e =>
        {
            e.ToTable("player_reports");
            e.Property(r => r.Reason).HasMaxLength(20);
            e.Property(r => r.Details).HasMaxLength(500);
            e.Property(r => r.ReportedName).HasMaxLength(30);
            e.Property(r => r.Status).HasMaxLength(20);
            e.HasIndex(r => new { r.ReporterId, r.ReportedId, r.Reason }).IsUnique(); // one report per reason per pair
            e.HasIndex(r => new { r.Status, r.CreatedAt });
            e.HasIndex(r => r.ReportedId);
        });

        b.Entity<Tournament>(e =>
        {
            e.ToTable("tournaments");
            e.Property(t => t.Id).HasMaxLength(40);
            e.Property(t => t.Kind).HasMaxLength(20);
            e.Property(t => t.Status).HasMaxLength(20);
            e.HasIndex(t => new { t.Status, t.EndsAt });
        });

        b.Entity<TournamentAttempt>(e =>
        {
            e.ToTable("tournament_attempts");
            e.Property(a => a.TournamentId).HasMaxLength(40);
            e.Property(a => a.Source).HasMaxLength(20);
            e.HasIndex(a => new { a.TournamentId, a.PlayerId });
            e.HasIndex(a => new { a.TournamentId, a.Solved, a.TimeMs });
            e.HasOne(a => a.Tournament).WithMany().HasForeignKey(a => a.TournamentId);
            e.HasOne(a => a.Player).WithMany().HasForeignKey(a => a.PlayerId);
        });

        b.Entity<PlayerRefreshToken>(e =>
        {
            e.ToTable("player_refresh_tokens");
            e.Property(t => t.TokenHash).HasMaxLength(128);
            e.HasIndex(t => t.TokenHash).IsUnique();
            e.HasIndex(t => t.PlayerId);
            e.HasOne<Player>().WithMany().HasForeignKey(t => t.PlayerId);
        });

        b.Entity<Match>(e =>
        {
            e.ToTable("matches");
            e.Property(m => m.RoomCode).HasMaxLength(10);
            e.Property(m => m.MatchType).HasMaxLength(20);
            e.Property(m => m.Status).HasMaxLength(20);
            e.Property(m => m.PuzzleId).HasMaxLength(100);
            e.Property(m => m.Region).HasMaxLength(20);
            e.HasIndex(m => m.Status);
            e.HasIndex(m => m.CreatedAt);
            e.HasOne<Player>().WithMany().HasForeignKey(m => m.WinnerPlayerId);
        });

        b.Entity<MatchPlayer>(e =>
        {
            e.ToTable("match_players");
            e.Property(p => p.Status).HasMaxLength(20);
            e.HasIndex(p => new { p.MatchId, p.PlayerId }).IsUnique();
            e.HasIndex(p => new { p.MatchId, p.Position }).IsUnique();
            e.HasIndex(p => p.PlayerId);
            e.HasOne(p => p.Match).WithMany(m => m.Players).HasForeignKey(p => p.MatchId);
            e.HasOne(p => p.Player).WithMany().HasForeignKey(p => p.PlayerId);
        });

        b.Entity<MatchEvent>(e =>
        {
            e.ToTable("match_events");
            e.Property(x => x.EventType).HasMaxLength(50);
            e.HasIndex(x => new { x.MatchId, x.PlayerId });
            e.HasOne<Match>().WithMany().HasForeignKey(x => x.MatchId);
            e.HasOne<Player>().WithMany().HasForeignKey(x => x.PlayerId);
        });

        b.Entity<PlayerStats>(e =>
        {
            e.ToTable("player_stats");
            e.HasKey(s => s.PlayerId);
            e.HasIndex(s => s.Rating);
        });

        b.Entity<RewardTransaction>(e =>
        {
            e.ToTable("reward_transactions");
            e.Property(r => r.TransactionType).HasMaxLength(30);
            e.Property(r => r.TournamentId).HasMaxLength(40);
            // One reward of each type per player per match / tournament: makes payouts idempotent.
            // (NULLs are distinct in both SQLite and PostgreSQL, so the two indexes don't collide.)
            e.HasIndex(r => new { r.PlayerId, r.MatchId, r.TransactionType }).IsUnique();
            e.HasIndex(r => new { r.PlayerId, r.TournamentId, r.TransactionType }).IsUnique();
            e.HasIndex(r => new { r.PlayerId, r.TransactionType, r.CreatedAt });
            e.HasOne<Player>().WithMany().HasForeignKey(r => r.PlayerId);
            e.HasOne<Match>().WithMany().HasForeignKey(r => r.MatchId);
            e.HasOne<Tournament>().WithMany().HasForeignKey(r => r.TournamentId);
        });

        // snake_case column names to match the PostgreSQL schema; DateTimes are always UTC
        // (SQLite loses DateTimeKind, which would serialise without the trailing "Z").
        var utc = new ValueConverter<DateTime, DateTime>(v => v, v => DateTime.SpecifyKind(v, DateTimeKind.Utc));
        var utcNullable = new ValueConverter<DateTime?, DateTime?>(v => v, v => v.HasValue ? DateTime.SpecifyKind(v.Value, DateTimeKind.Utc) : v);
        foreach (var entity in b.Model.GetEntityTypes())
            foreach (var property in entity.GetProperties())
            {
                property.SetColumnName(ToSnakeCase(property.Name));
                if (property.ClrType == typeof(DateTime)) property.SetValueConverter(utc);
                else if (property.ClrType == typeof(DateTime?)) property.SetValueConverter(utcNullable);
            }
    }

    private static string ToSnakeCase(string name)
    {
        var sb = new StringBuilder(name.Length + 8);
        for (var i = 0; i < name.Length; i++)
        {
            var c = name[i];
            if (char.IsUpper(c))
            {
                if (i > 0) sb.Append('_');
                sb.Append(char.ToLowerInvariant(c));
            }
            else sb.Append(c);
        }
        return sb.ToString();
    }
}
