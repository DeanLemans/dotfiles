import com.mojang.brigadier.exceptions.CommandSyntaxException;
import io.papermc.paper.command.brigadier.BasicCommand;
import io.papermc.paper.command.brigadier.CommandSourceStack;
import io.papermc.paper.event.player.AsyncChatEvent;
import io.papermc.paper.math.BlockPosition;
import io.papermc.paper.math.Position;
import java.time.Duration;
import java.time.Instant;
import java.util.Collection;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ThreadLocalRandom;
import java.util.function.Function;
import java.util.stream.Collectors;
import java.util.stream.IntStream;
import java.util.stream.Stream;
import net.kyori.adventure.key.Key;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.Material;
import org.bukkit.OfflinePlayer;
import org.bukkit.Particle;
import org.bukkit.Sound;
import org.bukkit.SoundCategory;
import org.bukkit.block.Block;
import org.bukkit.block.BlockFace;
import org.bukkit.block.data.BlockData;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.plugin.Plugin;
import org.bukkit.potion.PotionEffect;
import org.bukkit.potion.PotionEffectType;

// /goon, /goon johnpork + /goon <player>, offline ones hear it when they join, yourself = paradox. from github.com/Bazzeman/KaasCore
public final class Goon implements BasicCommand, Listener {
	private static final int TOO_MUCH = 8;
	private static final Duration WITHIN = Duration.ofMinutes(1);
	private static final Duration PUNISHMENT = Duration.ofMinutes(5);
	// + under your feet, this far each way
	private static final int CROSS_ARM = 3;
	private static final int CROSS_SEEN_FROM = 48;
	private static final int CROSS_TICKS = 5 * ServerTweaks.SECOND;
	private static final List<Material> WHITES = List.of(Material.WHITE_CONCRETE, Material.WHITE_WOOL, Material.SNOW_BLOCK,
		Material.QUARTZ_BLOCK, Material.CALCITE, Material.BONE_BLOCK);
	private static final String JOHN_PORK = "johnpork";
	private static final Key JOHN_PORK_BUFF = Key.key("server_tweaks", "john_pork");
	private final Plugin plugin;
	private final Paradox paradox;
	private final Map<UUID, List<Instant>> gooned = new HashMap<>();
	// chat reads it from another thread
	private final Map<UUID, Instant> punishedUntil = new ConcurrentHashMap<>();

	Goon(Plugin plugin) {
		this.plugin = plugin;
		paradox = new Paradox(plugin);
	}

	@Override
	public void execute(CommandSourceStack source, String[] arguments) throws CommandSyntaxException {
		var player = source.getPlayerOrThrow();
		if (arguments.length == 0) {
			goon(player, " is gooning!");
			return;
		}
		if (arguments[0].equalsIgnoreCase(JOHN_PORK)) {
			goonToJohnPork(player);
			return;
		}
		if (arguments[0].equalsIgnoreCase(player.getName())) {
			if (goon(player, " is gooning to themself!")) paradox.create(player);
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
		return ServerTweaks.suggestPlayers(plugin.getServer(), arguments, JOHN_PORK);
	}

	// also /johnpork answer. doesnt count for TOO_MUCH
	void goonToJohnPork(Player player) {
		if (isStillPunished(player)) return;
		ServerTweaks.announce(player, " is gooning to john pork!");
		show(player);
		var left = player.getCooldown(JOHN_PORK_BUFF);
		if (left > 0) {
			player.sendMessage(Component.text("john pork needs a break, next buff in " + (left / ServerTweaks.SECOND / 60 + 1) + " min", NamedTextColor.RED));
			return;
		}
		player.setCooldown(JOHN_PORK_BUFF, 5 * 60 * ServerTweaks.SECOND);
		JohnPork.countWorship(plugin, player);
		player.addPotionEffect(new PotionEffect(PotionEffectType.SPEED, 30 * ServerTweaks.SECOND, 1));
		player.addPotionEffect(new PotionEffect(PotionEffectType.JUMP_BOOST, 30 * ServerTweaks.SECOND, 2));
		player.addPotionEffect(new PotionEffect(PotionEffectType.SLOW_FALLING, 30 * ServerTweaks.SECOND, 0));
		player.getWorld().playSound(player.getLocation(), Sound.ENTITY_PIG_AMBIENT, SoundCategory.PLAYERS, 1, 1);
		player.getWorld().spawnParticle(Particle.HEART, player.getLocation().add(0, 1, 0), 15, 0.5, 0.5, 0.5);
		player.sendMessage(Component.text("john pork is proud of you, fly little piggy", NamedTextColor.YELLOW));
	}

	// false = still punished
	private boolean goon(Player player, String what) {
		if (!announce(player, what)) return false;
		show(player);
		return true;
	}

	// also /diddy + /epstein: same limit, but doesnt look like gooning. false = still punished
	boolean announce(Player player, String what) {
		if (isStillPunished(player)) return false;
		ServerTweaks.announce(player, what);
		var now = Instant.now();
		var recent = recent(gooned.getOrDefault(player.getUniqueId(), List.of()), now);
		gooned.put(player.getUniqueId(), recent);
		if (recent.size() >= TOO_MUCH) punish(player, now);
		return true;
	}

	// true = told them
	private boolean isStillPunished(Player player) {
		if (!isPunished(player)) return false;
		player.sendMessage(Component.text("god is still watching you, wait a bit", NamedTextColor.RED));
		return true;
	}

	private void show(Player player) {
		var sound = ThreadLocalRandom.current().nextBoolean() ? Sound.BLOCK_SLIME_BLOCK_BREAK : Sound.BLOCK_HONEY_BLOCK_BREAK;
		player.getWorld().playSound(player.getLocation(), sound, SoundCategory.PLAYERS, 1, 1);
		player.getWorld().spawnParticle(Particle.WHITE_SMOKE, player.getLocation().add(0, 0.7, 0), 50, 0.15, 0.1, 0.15, 0.1);
		colorGround(player);
	}

	// only what players see, real blocks stay. full blocks only, else they stand in it
	private void colorGround(Player player) {
		var middle = player.getLocation().subtract(0, 1, 0).getBlock();
		var cross = Stream.of(BlockFace.NORTH, BlockFace.EAST, BlockFace.SOUTH, BlockFace.WEST)
			.flatMap(way -> IntStream.rangeClosed(0, CROSS_ARM).mapToObj(steps -> middle.getRelative(way, steps)))
			.distinct().filter(block -> block.getType().isOccluding()).toList();
		if (cross.isEmpty()) return;
		var color = WHITES.get(ThreadLocalRandom.current().nextInt(WHITES.size())).createBlockData();
		var viewers = middle.getWorld().getNearbyPlayers(player.getLocation(), CROSS_SEEN_FROM);
		for (var viewer : viewers) viewer.sendMultiBlockChange(blocks(cross, block -> color));
		plugin.getServer().getScheduler().runTaskLater(plugin, () -> {
			// unloaded = client forgot it too
			var loaded = cross.stream().filter(block -> block.getWorld().isChunkLoaded(block.getX() >> 4, block.getZ() >> 4)).toList();
			for (var viewer : viewers)
				if (viewer.isOnline() && viewer.getWorld().equals(middle.getWorld()))
					viewer.sendMultiBlockChange(blocks(loaded, Block::getBlockData));
		}, CROSS_TICKS);
	}

	private static Map<BlockPosition, BlockData> blocks(List<Block> blocks, Function<Block, BlockData> look) {
		return blocks.stream().collect(Collectors.toMap(block -> Position.block(block.getX(), block.getY(), block.getZ()), look));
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
