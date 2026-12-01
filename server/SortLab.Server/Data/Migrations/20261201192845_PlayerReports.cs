using System;
using Microsoft.EntityFrameworkCore.Migrations;
using Npgsql.EntityFrameworkCore.PostgreSQL.Metadata;

#nullable disable

namespace SortLab.Server.Data.Migrations
{
    /// <inheritdoc />
    public partial class PlayerReports : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "player_reports",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    reporter_id = table.Column<Guid>(type: "uuid", nullable: false),
                    reported_id = table.Column<Guid>(type: "uuid", nullable: false),
                    reason = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    details = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    reported_name = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    match_id = table.Column<Guid>(type: "uuid", nullable: true),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    created_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_player_reports", x => x.id);
                });

            migrationBuilder.CreateIndex(
                name: "IX_player_reports_reported_id",
                table: "player_reports",
                column: "reported_id");

            migrationBuilder.CreateIndex(
                name: "IX_player_reports_reporter_id_reported_id_reason",
                table: "player_reports",
                columns: new[] { "reporter_id", "reported_id", "reason" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_player_reports_status_created_at",
                table: "player_reports",
                columns: new[] { "status", "created_at" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "player_reports");
        }
    }
}
