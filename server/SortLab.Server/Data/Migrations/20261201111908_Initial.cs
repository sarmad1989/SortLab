using System;
using Microsoft.EntityFrameworkCore.Migrations;
using Npgsql.EntityFrameworkCore.PostgreSQL.Metadata;

#nullable disable

namespace SortLab.Server.Data.Migrations
{
    /// <inheritdoc />
    public partial class Initial : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "players",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    display_name = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    avatar_id = table.Column<string>(type: "character varying(50)", maxLength: 50, nullable: true),
                    account_type = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    country_code = table.Column<string>(type: "character varying(5)", maxLength: 5, nullable: true),
                    region = table.Column<string>(type: "character varying(5)", maxLength: 5, nullable: true),
                    friend_code = table.Column<string>(type: "character varying(12)", maxLength: 12, nullable: true),
                    google_subject = table.Column<string>(type: "character varying(64)", maxLength: 64, nullable: true),
                    email = table.Column<string>(type: "character varying(254)", maxLength: 254, nullable: true),
                    total_matches = table.Column<int>(type: "integer", nullable: false),
                    total_wins = table.Column<int>(type: "integer", nullable: false),
                    total_xp = table.Column<long>(type: "bigint", nullable: false),
                    coins = table.Column<long>(type: "bigint", nullable: false),
                    created_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    last_seen_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_players", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "tournaments",
                columns: table => new
                {
                    id = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    kind = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    seed = table.Column<long>(type: "bigint", nullable: false),
                    difficulty = table.Column<int>(type: "integer", nullable: false),
                    puzzle_version = table.Column<int>(type: "integer", nullable: false),
                    starts_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    ends_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    finalized_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_tournaments", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "matches",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    room_code = table.Column<string>(type: "character varying(10)", maxLength: 10, nullable: true),
                    match_type = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    is_private = table.Column<bool>(type: "boolean", nullable: false),
                    puzzle_id = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: false),
                    puzzle_seed = table.Column<long>(type: "bigint", nullable: false),
                    puzzle_version = table.Column<int>(type: "integer", nullable: false),
                    max_players = table.Column<short>(type: "smallint", nullable: false),
                    duration_seconds = table.Column<int>(type: "integer", nullable: false),
                    started_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    ended_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    winner_player_id = table.Column<Guid>(type: "uuid", nullable: true),
                    region = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: true),
                    created_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_matches", x => x.id);
                    table.ForeignKey(
                        name: "FK_matches_players_winner_player_id",
                        column: x => x.winner_player_id,
                        principalTable: "players",
                        principalColumn: "id");
                });

            migrationBuilder.CreateTable(
                name: "player_friends",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    requester_id = table.Column<Guid>(type: "uuid", nullable: false),
                    addressee_id = table.Column<Guid>(type: "uuid", nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    created_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    responded_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_player_friends", x => x.id);
                    table.ForeignKey(
                        name: "FK_player_friends_players_addressee_id",
                        column: x => x.addressee_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_player_friends_players_requester_id",
                        column: x => x.requester_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "player_refresh_tokens",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    token_hash = table.Column<string>(type: "character varying(128)", maxLength: 128, nullable: false),
                    expires_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    created_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    revoked_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    replaced_by_id = table.Column<long>(type: "bigint", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_player_refresh_tokens", x => x.id);
                    table.ForeignKey(
                        name: "FK_player_refresh_tokens_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "player_stats",
                columns: table => new
                {
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    total_games = table.Column<int>(type: "integer", nullable: false),
                    wins = table.Column<int>(type: "integer", nullable: false),
                    losses = table.Column<int>(type: "integer", nullable: false),
                    draws = table.Column<int>(type: "integer", nullable: false),
                    rating = table.Column<int>(type: "integer", nullable: false),
                    best_completion_ms = table.Column<long>(type: "bigint", nullable: true),
                    current_streak = table.Column<int>(type: "integer", nullable: false),
                    best_streak = table.Column<int>(type: "integer", nullable: false),
                    updated_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_player_stats", x => x.player_id);
                    table.ForeignKey(
                        name: "FK_player_stats_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "tournament_attempts",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    tournament_id = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    source = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    started_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    submitted_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    solved = table.Column<bool>(type: "boolean", nullable: false),
                    flagged = table.Column<bool>(type: "boolean", nullable: false),
                    moves = table.Column<int>(type: "integer", nullable: false),
                    time_ms = table.Column<long>(type: "bigint", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_tournament_attempts", x => x.id);
                    table.ForeignKey(
                        name: "FK_tournament_attempts_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_tournament_attempts_tournaments_tournament_id",
                        column: x => x.tournament_id,
                        principalTable: "tournaments",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "match_events",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    match_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    event_type = table.Column<string>(type: "character varying(50)", maxLength: 50, nullable: false),
                    event_data = table.Column<string>(type: "text", nullable: true),
                    server_received_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_match_events", x => x.id);
                    table.ForeignKey(
                        name: "FK_match_events_matches_match_id",
                        column: x => x.match_id,
                        principalTable: "matches",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_match_events_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "match_players",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    match_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    position = table.Column<short>(type: "smallint", nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    moves_count = table.Column<int>(type: "integer", nullable: false),
                    progress = table.Column<int>(type: "integer", nullable: false),
                    completion_time_ms = table.Column<long>(type: "bigint", nullable: true),
                    finish_received_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    final_rank = table.Column<short>(type: "smallint", nullable: true),
                    score = table.Column<int>(type: "integer", nullable: false),
                    is_disconnected = table.Column<bool>(type: "boolean", nullable: false),
                    is_flagged = table.Column<bool>(type: "boolean", nullable: false),
                    joined_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_match_players", x => x.id);
                    table.ForeignKey(
                        name: "FK_match_players_matches_match_id",
                        column: x => x.match_id,
                        principalTable: "matches",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_match_players_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "reward_transactions",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    match_id = table.Column<Guid>(type: "uuid", nullable: true),
                    tournament_id = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: true),
                    transaction_type = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    coins_delta = table.Column<int>(type: "integer", nullable: false),
                    xp_delta = table.Column<int>(type: "integer", nullable: false),
                    created_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_reward_transactions", x => x.id);
                    table.ForeignKey(
                        name: "FK_reward_transactions_matches_match_id",
                        column: x => x.match_id,
                        principalTable: "matches",
                        principalColumn: "id");
                    table.ForeignKey(
                        name: "FK_reward_transactions_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_reward_transactions_tournaments_tournament_id",
                        column: x => x.tournament_id,
                        principalTable: "tournaments",
                        principalColumn: "id");
                });

            migrationBuilder.CreateIndex(
                name: "IX_match_events_match_id_player_id",
                table: "match_events",
                columns: new[] { "match_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "IX_match_events_player_id",
                table: "match_events",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "IX_match_players_match_id_player_id",
                table: "match_players",
                columns: new[] { "match_id", "player_id" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_match_players_match_id_position",
                table: "match_players",
                columns: new[] { "match_id", "position" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_match_players_player_id",
                table: "match_players",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "IX_matches_created_at",
                table: "matches",
                column: "created_at");

            migrationBuilder.CreateIndex(
                name: "IX_matches_status",
                table: "matches",
                column: "status");

            migrationBuilder.CreateIndex(
                name: "IX_matches_winner_player_id",
                table: "matches",
                column: "winner_player_id");

            migrationBuilder.CreateIndex(
                name: "IX_player_friends_addressee_id",
                table: "player_friends",
                column: "addressee_id");

            migrationBuilder.CreateIndex(
                name: "IX_player_friends_requester_id_addressee_id",
                table: "player_friends",
                columns: new[] { "requester_id", "addressee_id" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_player_refresh_tokens_player_id",
                table: "player_refresh_tokens",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "IX_player_refresh_tokens_token_hash",
                table: "player_refresh_tokens",
                column: "token_hash",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_player_stats_rating",
                table: "player_stats",
                column: "rating");

            migrationBuilder.CreateIndex(
                name: "IX_players_friend_code",
                table: "players",
                column: "friend_code",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_players_google_subject",
                table: "players",
                column: "google_subject",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_reward_transactions_match_id",
                table: "reward_transactions",
                column: "match_id");

            migrationBuilder.CreateIndex(
                name: "IX_reward_transactions_player_id_match_id_transaction_type",
                table: "reward_transactions",
                columns: new[] { "player_id", "match_id", "transaction_type" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_reward_transactions_player_id_tournament_id_transaction_type",
                table: "reward_transactions",
                columns: new[] { "player_id", "tournament_id", "transaction_type" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_reward_transactions_player_id_transaction_type_created_at",
                table: "reward_transactions",
                columns: new[] { "player_id", "transaction_type", "created_at" });

            migrationBuilder.CreateIndex(
                name: "IX_reward_transactions_tournament_id",
                table: "reward_transactions",
                column: "tournament_id");

            migrationBuilder.CreateIndex(
                name: "IX_tournament_attempts_player_id",
                table: "tournament_attempts",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "IX_tournament_attempts_tournament_id_player_id",
                table: "tournament_attempts",
                columns: new[] { "tournament_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "IX_tournament_attempts_tournament_id_solved_time_ms",
                table: "tournament_attempts",
                columns: new[] { "tournament_id", "solved", "time_ms" });

            migrationBuilder.CreateIndex(
                name: "IX_tournaments_status_ends_at",
                table: "tournaments",
                columns: new[] { "status", "ends_at" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "match_events");

            migrationBuilder.DropTable(
                name: "match_players");

            migrationBuilder.DropTable(
                name: "player_friends");

            migrationBuilder.DropTable(
                name: "player_refresh_tokens");

            migrationBuilder.DropTable(
                name: "player_stats");

            migrationBuilder.DropTable(
                name: "reward_transactions");

            migrationBuilder.DropTable(
                name: "tournament_attempts");

            migrationBuilder.DropTable(
                name: "matches");

            migrationBuilder.DropTable(
                name: "tournaments");

            migrationBuilder.DropTable(
                name: "players");
        }
    }
}
