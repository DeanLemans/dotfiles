import com.mojang.brigadier.exceptions.CommandSyntaxException;
import io.papermc.paper.command.brigadier.BasicCommand;
import io.papermc.paper.command.brigadier.CommandSourceStack;
import io.papermc.paper.event.player.AsyncChatEvent;
import java.time.Duration;
import java.time.Instant;
import java.util.Collection;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ThreadLocalRandom;
import java.util.stream.Stream;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.OfflinePlayer;
import org.bukkit.Particle;
import org.bukkit.Sound;
import org.bukkit.SoundCategory;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.plugin.Plugin;
import org.bukkit.potion.PotionEffect;
import org.bukkit.potion.PotionEffectType;

// /goon + /goon <player>, offline ones hear it when they join. from github.com/Bazzeman/KaasCore
public final class Goon implements BasicCommand, Listener {
	private static final int TOO_MUCH = 8;
	private static final Duration WITHIN = Duration.ofMinutes(1);
	private static final Duration PUNISHMENT = Duration.ofMinutes(5);
	private final Plugin plugin;
	private final Map<UUID, List<Instant>> gooned = new HashMap<>();
	// chat reads it from another thread
	private final Map<UUID, Instant> punishedUntil = new ConcurrentHashMap<>();

	Goon(Plugin plugin) {
		this.plugin = plugin;
	}

	@Override
	public void execute(CommandSourceStack source, String[] arguments) throws CommandSyntaxException {
		var player = source.getPlayerOrThrow();
		if (arguments.length == 0) {
			goon(player, " is gooning!");
			return;
		}
		// w/o asking mojang ∴ only who was here before
		OfflinePlayer target = plugin.getServer().getPlayerExact(arguments[0]);
		if (target == null) target = plugin.getServer().getOfflinePlayerIfCached(arguments[0]);
		if (target == null) {
			player.sendMessage(Component.text("never seen " + arguments[0] + " here", NamedTextColor.RED));
			return;
		}
		if (!goon(player, " is gooning to " + target.getName() + "!") || target.isOnline()) return;
		var names = new LinkedHashSet<>(plugin.getConfig().getStringList(path(target)));
		names.add(player.getName());
		plugin.getConfig().set(path(target), List.copyOf(names));
		plugin.saveConfig();
	}

	@Override
	public Collection<String> suggest(CommandSourceStack source, String[] arguments) {
		if (arguments.length > 1) return List.of();
		var typed = Stream.of(arguments).findFirst().orElse("").toLowerCase(Locale.ROOT);
		return plugin.getServer().getOnlinePlayers().stream().map(Player::getName)
			.filter(name -> name.toLowerCase(Locale.ROOT).startsWith(typed)).toList();
	}

	// false = still punished
	boolean goon(Player player, String what) {
		var now = Instant.now();
		if (isPunished(player)) {
			player.sendMessage(Component.text("god is still watching you, wait a bit", NamedTextColor.RED));
			return false;
		}
		ServerTweaks.announce(player, what);
		var sound = ThreadLocalRandom.current().nextBoolean() ? Sound.BLOCK_SLIME_BLOCK_BREAK : Sound.BLOCK_HONEY_BLOCK_BREAK;
		player.getWorld().playSound(player.getLocation(), sound, SoundCategory.PLAYERS, 1, 1);
		player.getWorld().spawnParticle(Particle.WHITE_SMOKE, player.getLocation().add(0, 0.7, 0), 50, 0.15, 0.1, 0.15, 0.1);

		var recent = recent(gooned.getOrDefault(player.getUniqueId(), List.of()), now);
		gooned.put(player.getUniqueId(), recent);
		if (recent.size() >= TOO_MUCH) punish(player, now);
		return true;
	}

	// + the one now
	static List<Instant> recent(List<Instant> before, Instant now) {
		return Stream.concat(before.stream().filter(time -> time.isAfter(now.minus(WITHIN))), Stream.of(now)).toList();
	}

	private void punish(Player player, Instant now) {
		gooned.remove(player.getUniqueId());
		punishedUntil.put(player.getUniqueId(), now.plus(PUNISHMENT));
		for (var effect : List.of(PotionEffectType.WEAKNESS, PotionEffectType.SLOWNESS, PotionEffectType.BLINDNESS))
			player.addPotionEffect(new PotionEffect(effect, (int) PUNISHMENT.toSeconds() * ServerTweaks.SECOND, 0));
		player.getWorld().strikeLightning(player.getLocation());
		ServerTweaks.announce(player, " gooned too much + got punished by god!");
	}

	private boolean isPunished(Player player) {
		return Instant.now().isBefore(punishedUntil.getOrDefault(player.getUniqueId(), Instant.MIN));
	}

	@EventHandler
	public void onChat(AsyncChatEvent event) {
		if (!isPunished(event.getPlayer())) return;
		var renderer = event.renderer();
		event.renderer((player, name, message, viewer) -> renderer.render(player,
			Component.textOfChildren(name, Component.text(" (gooned too much)", NamedTextColor.RED)), message, viewer));
	}

	@EventHandler
	public void onJoin(PlayerJoinEvent event) {
		var player = event.getPlayer();
		var names = plugin.getConfig().getStringList(path(player));
		if (names.isEmpty()) return;
		player.sendMessage(Component.text("while you were gone these gooned to you: " + String.join(", ", names), NamedTextColor.YELLOW));
		player.addPotionEffect(new PotionEffect(PotionEffectType.GLOWING, 30 * ServerTweaks.SECOND, 0));
		player.playSound(player.getLocation(), Sound.BLOCK_SLIME_BLOCK_BREAK, SoundCategory.PLAYERS, 1, 1);
		plugin.getConfig().set(path(player), null);
		plugin.saveConfig();
	}

	private static String path(OfflinePlayer player) {
		return "gooned-by." + player.getUniqueId();
	}
}
