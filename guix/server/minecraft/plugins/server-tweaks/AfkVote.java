import java.time.Duration;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import net.kyori.adventure.audience.Audience;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.event.ClickCallback;
import net.kyori.adventure.text.event.ClickEvent;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.plugin.Plugin;

// others vote if somebody afk gets kicked, once per time they go afk
public final class AfkVote implements Listener {
	private static final Duration AFK = Duration.ofMinutes(15);
	private static final Duration VOTING = Duration.ofMinutes(2);
	private final Plugin plugin;
	// afk player > who voted, true = kick
	private final Map<UUID, Map<String, Boolean>> votes = new HashMap<>();

	AfkVote(Plugin plugin) {
		this.plugin = plugin;
		plugin.getServer().getScheduler().runTaskTimer(plugin, this::check, 60 * ServerTweaks.SECOND, 60 * ServerTweaks.SECOND);
	}

	private void check() {
		var server = plugin.getServer();
		votes.keySet().removeIf(id -> !isAfk(server.getPlayer(id)));
		for (var player : server.getOnlinePlayers())
			if (isAfk(player) && !votes.containsKey(player.getUniqueId()) && server.getOnlinePlayers().size() > 1) ask(player);
	}

	// null = left
	private static boolean isAfk(Player player) {
		return player != null && player.getIdleDuration().compareTo(AFK) >= 0;
	}

	private void ask(Player afk) {
		var voted = new HashMap<String, Boolean>();
		votes.put(afk.getUniqueId(), voted);
		var question = Component.textOfChildren(afk.teamDisplayName(),
			Component.text(" is afk for " + AFK.toMinutes() + " minutes, kick? ", NamedTextColor.YELLOW),
			button("[yes]", NamedTextColor.GREEN, voted, true), Component.space(), button("[no]", NamedTextColor.RED, voted, false));
		Audience.audience(plugin.getServer().getOnlinePlayers().stream().filter(player -> !player.equals(afk)).toList()).sendMessage(question);
		plugin.getServer().getScheduler().runTaskLater(plugin, () -> count(afk.getUniqueId(), voted), VOTING.toSeconds() * ServerTweaks.SECOND);
	}

	// last click counts
	private static Component button(String label, NamedTextColor color, Map<String, Boolean> voted, boolean kick) {
		return Component.text(label, color).clickEvent(ClickEvent.callback(audience -> {
			voted.put(((Player) audience).getName(), kick);
			audience.sendMessage(Component.text("voted " + (kick ? "yes" : "no"), NamedTextColor.YELLOW));
		}, options -> options.uses(ClickCallback.UNLIMITED_USES).lifetime(VOTING)));
	}

	private void count(UUID id, Map<String, Boolean> voted) {
		var player = plugin.getServer().getPlayer(id);
		var yes = names(voted, true);
		var no = names(voted, false);
		// came back = no kick
		if (!isAfk(player) || yes.size() <= no.size()) return;
		plugin.getConfig().set(path(player) + ".yes", yes);
		plugin.getConfig().set(path(player) + ".no", no);
		plugin.saveConfig();
		ServerTweaks.announce(player, " got kicked for being afk, " + yes.size() + " yes, " + no.size() + " no");
		player.kick(Component.text("you were afk, others voted to kick you. just join again"));
	}

	private static List<String> names(Map<String, Boolean> voted, boolean kick) {
		return voted.entrySet().stream().filter(vote -> vote.getValue() == kick).map(Map.Entry::getKey).sorted().toList();
	}

	@EventHandler
	public void onJoin(PlayerJoinEvent event) {
		var player = event.getPlayer();
		var kicked = plugin.getConfig().getConfigurationSection(path(player));
		if (kicked == null) return;
		var no = kicked.getStringList("no");
		player.sendMessage(Component.text("you got kicked for being afk. voted yes: " + String.join(", ", kicked.getStringList("yes"))
			+ (no.isEmpty() ? "" : ". voted no: " + String.join(", ", no)), NamedTextColor.YELLOW));
		plugin.getConfig().set(path(player), null);
		plugin.saveConfig();
	}

	private static String path(Player player) {
		return "kicked-by." + player.getUniqueId();
	}
}
