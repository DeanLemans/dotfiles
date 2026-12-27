import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.plugin.java.JavaPlugin;

// players w/ scoreboard tag admin get the commands in plugin.yml. add/remove: mc cmd purpur "tag <player> add admin", then they rejoin
public final class Admin extends JavaPlugin implements Listener {
	@Override
	public void onEnable() {
		getServer().getPluginManager().registerEvents(this, this);
	}

	@EventHandler
	public void onJoin(PlayerJoinEvent event) {
		var player = event.getPlayer();
		if (!player.getScoreboardTags().contains("admin")) return;
		player.addAttachment(this, "admin", true);
		// client got its command list before this
		player.updateCommands();
	}
}
