using System.Text;

namespace SortLab.Server.Api;

/// <summary>
/// Blocks offensive or misleading display names (other players see them). Deliberately simple:
/// normalises leetspeak and spacing, then checks a word list. Reports catch what this misses.
/// </summary>
public static class NameFilter
{
    // Kept short on purpose; extend from real reports.
    private static readonly string[] Blocked =
    [
        // English
        "fuck", "fuk", "shit", "bitch", "cunt", "dick", "cock", "pussy", "whore", "slut", "nigger", "nigga",
        "fag", "rapist", "porn", "sex", "nazi", "hitler", "bastard", "asshole",
        // Urdu / Hindi (romanised)
        "chutiya", "chutia", "bhenchod", "behenchod", "bhosdi", "madarchod", "maderchod", "gandu", "gaandu",
        "randi", "kutta", "kutti", "harami", "haramzada", "lund", "lauda", "loda", "chod", "bhadwa", "kanjar",
    ];

    // Names that could impersonate staff or the system.
    private static readonly string[] Reserved = ["admin", "moderator", "sortlab", "support", "official", "deletedplayer", "system"];

    public static bool IsAllowed(string name)
    {
        var n = Normalise(name);
        return !Blocked.Any(n.Contains) && !Reserved.Any(r => n.Contains(r));
    }

    private static string Normalise(string s)
    {
        var sb = new StringBuilder(s.Length);
        foreach (var ch in s.ToLowerInvariant())
        {
            var c = ch switch
            {
                '0' => 'o', '1' => 'i', '3' => 'e', '4' => 'a', '5' => 's', '7' => 't', '8' => 'b', '@' => 'a', '$' => 's',
                _ => ch,
            };
            if (char.IsLetter(c)) sb.Append(c); // drop spaces, underscores, digits used as separators
        }
        return sb.ToString();
    }
}
