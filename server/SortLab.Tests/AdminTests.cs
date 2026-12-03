using System.Net;
using System.Net.Http.Headers;
using System.Text;

namespace SortLab.Tests;

public class AdminTests
{
    private const string Password = "test-admin-password-123";

    private static AuthenticationHeaderValue Basic(string user, string pass) =>
        new("Basic", Convert.ToBase64String(Encoding.UTF8.GetBytes($"{user}:{pass}")));

    [Fact]
    public async Task Admin_page_is_hidden_without_a_configured_password()
    {
        await using var factory = new SortLabFactory();
        var http = factory.CreateClient();
        Assert.Equal(HttpStatusCode.NotFound, (await http.GetAsync("/admin")).StatusCode);

        await using var weak = new SortLabFactory();
        weak.Settings["Admin:Password"] = "short";
        Assert.Equal(HttpStatusCode.NotFound, (await weak.CreateClient().GetAsync("/admin")).StatusCode);
    }

    [Fact]
    public async Task Admin_page_requires_the_password_and_lists_players()
    {
        await using var factory = new SortLabFactory();
        factory.Settings["Admin:Password"] = Password;
        await using var alice = await TestPlayer.CreateAsync(factory, "Alice");
        await using var bob = await TestPlayer.CreateAsync(factory, "Bob<script>");
        var http = factory.CreateClient();

        var anonymous = await http.GetAsync("/admin");
        Assert.Equal(HttpStatusCode.Unauthorized, anonymous.StatusCode);
        Assert.Contains("Basic", anonymous.Headers.WwwAuthenticate.ToString());

        var wrong = new HttpRequestMessage(HttpMethod.Get, "/admin");
        wrong.Headers.Authorization = Basic("admin", "nope-nope-nope-nope");
        Assert.Equal(HttpStatusCode.Unauthorized, (await http.SendAsync(wrong)).StatusCode);

        var ok = new HttpRequestMessage(HttpMethod.Get, "/admin");
        ok.Headers.Authorization = Basic("admin", Password);
        var page = await http.SendAsync(ok);
        Assert.Equal(HttpStatusCode.OK, page.StatusCode);
        Assert.Equal("no-store", page.Headers.CacheControl?.ToString());
        var html = await page.Content.ReadAsStringAsync();
        Assert.Contains("Alice", html);
        Assert.Contains(alice.Auth.PlayerId.ToString(), html);
        Assert.Contains(bob.Auth.PlayerId.ToString(), html);
        Assert.DoesNotContain("<script>", html);

        var search = new HttpRequestMessage(HttpMethod.Get, "/admin?q=ali");
        search.Headers.Authorization = Basic("admin", Password);
        var found = await (await http.SendAsync(search)).Content.ReadAsStringAsync();
        Assert.Contains(alice.Auth.PlayerId.ToString(), found);
        Assert.DoesNotContain(bob.Auth.PlayerId.ToString(), found);
    }
}

public class AppConfigTests
{
    [Fact]
    public async Task App_config_reports_the_minimum_build_without_sign_in()
    {
        await using var factory = new SortLabFactory();
        var json = await factory.CreateClient().GetStringAsync("/api/v1/app/config");
        Assert.Contains("\"minAndroidBuild\":0", json);

        await using var raised = new SortLabFactory();
        raised.Settings["App:MinAndroidBuild"] = "4";
        Assert.Contains("\"minAndroidBuild\":4", await raised.CreateClient().GetStringAsync("/api/v1/app/config"));
    }
}
