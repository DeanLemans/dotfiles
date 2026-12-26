import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.command.Command;
import org.bukkit.command.CommandSender;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.permissions.PermissionAttachment;
import org.bukkit.plugin.java.JavaPlugin;

// /totem: purpur takes totems from whole inventory (purpur.yml), only for players w/ this permission
public final class Totem extends JavaPlugin implements Listener {
	private static final String PERMISSION = "purpur.inventory_totem";
	// scoreboard tag ∵ game saves it + use_crystal_heart.mcfunction needs it
	private static final String TAG = "inventory_totem";
	private final Map<UUID, PermissionAttachment> permissions = new HashMap<>();

	@Override
	public void onEnable() {
		getServer().getPluginManager().registerEvents(this, this);
	}

	// permissions are gone after leaving
	@EventHandler
	public void onJoin(PlayerJoinEvent event) {
		var player = event.getPlayer();
		permissions.put(player.getUniqueId(), player.addAttachment(this));
		allow(player, player.getScoreboardTags().contains(TAG));
	}

	@Override
	public boolean onCommand(CommandSender sender, Command command, String label, String[] arguments) {
		if (!(sender instanceof Player player)) return false;
		var on = !player.removeScoreboardTag(TAG);
		if (on && !player.addScoreboardTag(TAG)) throw new IllegalStateException("cant add tag " + TAG + ", player has too many");
		allow(player, on);
		player.sendMessage(Component.text(on ? "totems work anywhere in your inventory now, same button turns it off"
			: "totems only work in your hands again", NamedTextColor.YELLOW));
		return true;
	}

	private void allow(Player player, boolean on) {
		permissions.get(player.getUniqueId()).setPermission(PERMISSION, on);
	}
}
