import com.mojang.brigadier.exceptions.CommandSyntaxException;
import io.papermc.paper.command.brigadier.BasicCommand;
import io.papermc.paper.command.brigadier.CommandSourceStack;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.damage.DamageSource;
import org.bukkit.damage.DamageType;
import org.bukkit.entity.Player;
import org.bukkit.plugin.Plugin;

// /pray <player>: most prayers = struck by lightning. first prayer starts the countdown
public final class Pray implements BasicCommand {
	private static final Duration WAIT = Duration.ofMinutes(10);
	private static final Duration COUNTDOWN = Duration.ofMinutes(2);
	// like real lightning
	private static final double DAMAGE = 5;
	private final Plugin plugin;
	private final Map<UUID, Instant> lastPrayer = new HashMap<>();
	// target > names of who prayed
	private final Map<UUID, List<String>> prayers = new HashMap<>();

	Pray(Plugin plugin) {
		this.plugin = plugin;
	}

	@Override
	public void execute(CommandSourceStack source, String[] arguments) throws CommandSyntaxException {
		var player = source.getPlayerOrThrow();
		if (arguments.length == 0) {
			player.sendMessage(Component.text("/pray <player>, most prayers = struck by lightning", NamedTextColor.YELLOW));
			return;
		}
		var target = ServerTweaks.findOnline(player, arguments[0]);
		if (target == null) return;
		var now = Instant.now();
		var left = Duration.between(now, lastPrayer.getOrDefault(player.getUniqueId(), Instant.EPOCH).plus(WAIT));
		if (left.isPositive()) {
			player.sendMessage(Component.text("god is tired of you, pray again in " + (left.toMinutes() + 1) + " min", NamedTextColor.RED));
			return;
		}
		lastPrayer.put(player.getUniqueId(), now);

		var first = prayers.isEmpty();
		prayers.computeIfAbsent(target.getUniqueId(), id -> new ArrayList<>()).add(player.getName());
		ServerTweaks.announce(player, " prayed for the downfall of " + target.getName() + "!"
			+ (first ? " most prayers in " + COUNTDOWN.toMinutes() + " min gets struck by lightning, /pray <player>" : ""));
		if (first) plugin.getServer().getScheduler().runTaskLater(plugin, this::judge, COUNTDOWN.toSeconds() * ServerTweaks.SECOND);
	}

	@Override
	public Collection<String> suggest(CommandSourceStack source, String[] arguments) {
		return ServerTweaks.suggestPlayers(plugin.getServer(), arguments);
	}

	private void judge() {
		// who left is safe
		prayers.keySet().removeIf(id -> plugin.getServer().getPlayer(id) == null);
		for (var id : mostPrayedFor(prayers)) {
			var target = plugin.getServer().getPlayer(id);
			ServerTweaks.announce(target, " got struck by god! prayed for by " + String.join(", ", prayers.get(id)));
			strike(target);
		}
		prayers.clear();
	}

	// only looks real ∴ no fire in somebodys base, damage is by hand
	static void strike(Player target) {
		target.getWorld().strikeLightningEffect(target.getLocation());
		target.damage(DAMAGE, DamageSource.builder(DamageType.LIGHTNING_BOLT).build());
	}

	// same amount = all of them
	static List<UUID> mostPrayedFor(Map<UUID, List<String>> prayers) {
		var most = prayers.values().stream().mapToInt(List::size).max().orElse(0);
		return prayers.keySet().stream().filter(id -> prayers.get(id).size() == most).toList();
	}
}
