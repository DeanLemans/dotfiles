import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.plugin.Plugin;

// players w/ scoreboard tag admin get the commands in plugin.yml. add/remove: mc cmd purpur "tag <player> add admin", then they rejoin
public final class AdminTag implements Listener {
	private final Plugin plugin;

	AdminTag(Plugin plugin) {
		this.plugin = plugin;
	}

	@EventHandler
	public void onJoin(PlayerJoinEvent event) {
		var player = event.getPlayer();
		if (!player.getScoreboardTags().contains("admin")) return;
		player.addAttachment(plugin, "admin", true);
		// client got its command list before this
		player.updateCommands();
	}
}
