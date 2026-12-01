namespace SortLab.Server.Live;

/// <summary>
/// Coarse matchmaking regions. Players are matched within their region first, then worldwide.
/// When regional servers exist, the same codes select the server.
/// </summary>
public static class Regions
{
    public const string NorthAmerica = "na";
    public const string SouthAmerica = "sa";
    public const string Europe = "eu";
    public const string MiddleEast = "me";
    public const string Africa = "af";
    public const string Asia = "as";
    public const string SouthAsia = "sas";
    public const string Oceania = "oc";

    public static readonly string[] All = [NorthAmerica, SouthAmerica, Europe, MiddleEast, Africa, Asia, SouthAsia, Oceania];

    public static bool IsValid(string? r) => r is not null && All.Contains(r);

    private static readonly Dictionary<string, string> CountryToRegion = Build();

    /// <summary>Region for an ISO 3166-1 alpha-2 country, or null if unknown.</summary>
    public static string? FromCountry(string? country) =>
        country is { Length: 2 } && CountryToRegion.TryGetValue(country.ToUpperInvariant(), out var r) ? r : null;

    private static Dictionary<string, string> Build()
    {
        var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        void Add(string region, string countries)
        {
            foreach (var c in countries.Split(' ', StringSplitOptions.RemoveEmptyEntries)) map[c] = region;
        }

        Add(NorthAmerica, "US CA MX GT BZ SV HN NI CR PA CU DO HT JM PR BS TT BB");
        Add(SouthAmerica, "BR AR CL CO PE VE EC BO PY UY GY SR");
        Add(Europe, "GB IE FR DE NL BE LU CH AT IT ES PT DK NO SE FI IS PL CZ SK HU SI HR BA RS ME MK AL GR BG RO MD UA BY LT LV EE RU MT CY");
        Add(MiddleEast, "TR SA AE QA KW BH OM YE IQ IR SY JO LB IL PS");
        Add(Africa, "EG LY TN DZ MA NG GH KE ET TZ UG ZA ZW ZM MZ AO CM CI SN SD RW");
        Add(SouthAsia, "PK IN BD LK NP BT MV AF");
        Add(Asia, "CN HK TW JP KR MN SG MY ID TH VN PH KH LA MM BN KZ UZ TM KG TJ");
        Add(Oceania, "AU NZ FJ PG");
        return map;
    }
}
