import java.io.File;
import java.util.regex.Pattern;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.event.ClickEvent;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.configuration.file.YamlConfiguration;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerCommandPreprocessEvent;
import org.bukkit.plugin.Plugin;

// asks first when a /imageframe create is big, too big = only offers a smaller one
public final class ImageSize implements Listener {
	private static final int BIG_SIDE = 6;
	// aliases from its plugin.yml
	private static final Pattern CREATE = Pattern.compile(
		"/((?:imageframe:)?(?:imageframe|iframe|if|frame) +create +\\S+ +\\S+) +(\\d{1,4}) +(\\d{1,4})( .*)?", Pattern.CASE_INSENSITIVE);
	private final int maxMaps;

	record Size(int width, int height) {
		int maps() {
			return width * height;
		}

		@Override
		public String toString() {
			return width + "x" + height;
		}
	}

	ImageSize(Plugin plugin) {
		// ⚠ its getConfig() is always null, it loads config.yml w/ its own code
		var config = new File(plugin.getServer().getPluginManager().getPlugin("ImageFrame").getDataFolder(), "config.yml");
		maxMaps = YamlConfiguration.loadConfiguration(config).getInt("Settings.MaxSize");
		if (maxMaps < 1) throw new IllegalStateException("no Settings.MaxSize in ImageFrames config.yml");
	}

	@EventHandler(ignoreCancelled = true)
	public void onCommand(PlayerCommandPreprocessEvent event) {
		var command = CREATE.matcher(event.getMessage());
		if (!command.matches()) return;
		var asked = new Size(Integer.parseInt(command.group(2)), Integer.parseInt(command.group(3)));
		// 0 = imageframe complains itself
		if (asked.maps() == 0) return;
		var smaller = smaller(asked, maxMaps);
		if (smaller.equals(asked)) return;

		event.setCancelled(true);
		var options = command.group(4) == null ? "" : command.group(4);
		var fits = asked.maps() <= maxMaps;
		var question = Component.text(asked + (fits ? " is pretty big. " : " is too big, max is " + maxMaps + " maps in total. "), NamedTextColor.YELLOW)
			.append(button("[make it " + smaller + "]", NamedTextColor.GREEN, command.group(1), smaller, options));
		if (fits) question = question.appendSpace().append(button("[keep " + asked + "]", NamedTextColor.AQUA, command.group(1), asked, options));
		event.getPlayer().sendMessage(question);
	}

	// performCommand doesnt come through onCommand again
	private static Component button(String label, NamedTextColor color, String command, Size size, String options) {
		return Component.text(label, color).clickEvent(ClickEvent.callback(audience ->
			((Player) audience).performCommand(command + " " + size.width + " " + size.height + options)));
	}

	// about the same shape, same size back = its fine
	static Size smaller(Size asked, int maxMaps) {
		var scale = Math.min(1, Math.min((double) BIG_SIDE / Math.max(asked.width, asked.height), Math.sqrt((double) maxMaps / asked.maps())));
		var rounded = new Size((int) Math.max(1, Math.round(asked.width * scale)), (int) Math.max(1, Math.round(asked.height * scale)));
		if (rounded.maps() <= maxMaps) return rounded;
		return new Size((int) Math.max(1, asked.width * scale), (int) Math.max(1, asked.height * scale));
	}
}
