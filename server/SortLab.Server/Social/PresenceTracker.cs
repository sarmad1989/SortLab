using System.Collections.Concurrent;

namespace SortLab.Server.Social;

/// <summary>Which players currently have a live hub connection (single-instance, in memory).</summary>
public sealed class PresenceTracker
{
    private readonly ConcurrentDictionary<Guid, int> _connections = new();

    public void Connected(Guid playerId) => _connections.AddOrUpdate(playerId, 1, (_, n) => n + 1);

    public void Disconnected(Guid playerId)
    {
        while (_connections.TryGetValue(playerId, out var n))
        {
            if (n <= 1 ? _connections.TryRemove(new KeyValuePair<Guid, int>(playerId, n)) : _connections.TryUpdate(playerId, n - 1, n))
                return;
        }
    }

    public bool IsOnline(Guid playerId) => _connections.ContainsKey(playerId);
}
