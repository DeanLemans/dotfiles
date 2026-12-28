import io.papermc.paper.datacomponent.item.ResolvableProfile;
import io.papermc.paper.entity.LookAnchor;
import java.util.List;
import java.util.concurrent.ThreadLocalRandom;
import java.util.function.Consumer;
import net.kyori.adventure.key.Key;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.Particle;
import org.bukkit.Sound;
import org.bukkit.SoundCategory;
import org.bukkit.attribute.Attribute;
import org.bukkit.entity.Mannequin;
import org.bukkit.entity.Player;
import org.bukkit.plugin.Plugin;
import org.bukkit.potion.PotionEffect;
import org.bukkit.potion.PotionEffectType;

// gooning to yourself: 1 of these, never damage or broken blocks
final class Paradox {
	private static final Key PARADOX = Key.key("server_tweaks", "paradox");
	private static final int WAIT_MINUTES = 5;
	private static final int LOOP_TICKS = 10 * ServerTweaks.SECOND;
	private static final int STARE_TICKS = 10 * ServerTweaks.SECOND;
	private static final int FLOAT_TICKS = 4 * ServerTweaks.SECOND;
	private static final int THROWN_BLOCKS = 100;
	// under the bedrock roof of the nether
	private static final int BELOW_ROOF = 120;
	private final Plugin plugin;
	private final List<Consumer<Player>> kinds = List.of(this::swallow, this::loop, this::meetPastSelf);

	Paradox(Plugin plugin) {
		this.plugin = plugin;
	}

	void create(Player player) {
		var left = player.getCooldown(PARADOX);
		if (left > 0) {
			player.sendMessage(Component.text("your last paradox isnt fixed yet, next one in " + (left / ServerTweaks.SECOND / 60 + 1) + " min", NamedTextColor.RED));
			return;
		}
		player.setCooldown(PARADOX, WAIT_MINUTES * 60 * ServerTweaks.SECOND);
		ServerTweaks.announce(player, " created a paradox!");
		player.getWorld().playSound(player.getLocation(), Sound.BLOCK_PORTAL_TRIGGER, SoundCategory.PLAYERS, 1, 1);
		player.getWorld().spawnParticle(Particle.REVERSE_PORTAL, player.getLocation().add(0, 1, 0), 100, 0.5, 1, 0.5);
		kinds.get(ThreadLocalRandom.current().nextInt(kinds.size())).accept(player);
	}

	private void swallow(Player player) {
		player.sendMessage(Component.text("the paradox swallows you", NamedTextColor.DARK_PURPLE));
		player.addPotionEffect(new PotionEffect(PotionEffectType.DARKNESS, 2 * FLOAT_TICKS, 0));
		player.addPotionEffect(new PotionEffect(PotionEffectType.NAUSEA, 2 * FLOAT_TICKS, 0));
		player.addPotionEffect(new PotionEffect(PotionEffectType.LEVITATION, FLOAT_TICKS, 1));
		// no safe spot = you fall back down
		player.addPotionEffect(new PotionEffect(PotionEffectType.SLOW_FALLING, 3 * FLOAT_TICKS, 0));
		later(player, FLOAT_TICKS, () -> {
			var world = player.getWorld();
			var highest = world.hasCeiling() ? BELOW_ROOF : world.getMaxHeight();
			var server = plugin.getServer();
			// vanilla one finds a spot w/o lava, water + fire. own sender ∴ nothing in chat of admins
			server.dispatchCommand(server.createCommandSender(answer -> {}), "minecraft:execute at " + player.getUniqueId()
				+ " run spreadplayers ~ ~ 0 " + THROWN_BLOCKS + " under " + highest + " false " + player.getUniqueId());
			world.playSound(player.getLocation(), Sound.ENTITY_ENDERMAN_TELEPORT, SoundCategory.PLAYERS, 1, 1);
		});
	}

	private void loop(Player player) {
		var place = player.getLocation();
		var health = player.getHealth();
		player.sendMessage(Component.text("you feel like you did this before", NamedTextColor.DARK_PURPLE));
		later(player, LOOP_TICKS, () -> {
			if (!player.teleport(place)) return;
			player.setHealth(Math.min(health, player.getAttribute(Attribute.MAX_HEALTH).getValue()));
			player.getWorld().playSound(place, Sound.ENTITY_ENDERMAN_TELEPORT, SoundCategory.PLAYERS, 1, 1);
			player.sendMessage(Component.text("you did this before", NamedTextColor.DARK_PURPLE));
		});
	}

	private void meetPastSelf(Player player) {
		player.sendMessage(Component.text("your past self saw that", NamedTextColor.DARK_PURPLE));
		var pastSelf = player.getWorld().spawn(player.getLocation(), Mannequin.class, copy -> {
			copy.setProfile(ResolvableProfile.resolvableProfile(player.getPlayerProfile()));
			copy.setDescription(Component.text("disappointed"));
			copy.customName(player.teamDisplayName());
			copy.setImmovable(true);
			copy.setInvulnerable(true);
			// gone after a restart too
			copy.setPersistent(false);
		});
		var stare = plugin.getServer().getScheduler().runTaskTimer(plugin, () -> {
			if (player.getWorld().equals(pastSelf.getWorld())) pastSelf.lookAt(player.getEyeLocation(), LookAnchor.EYES);
		}, 0, 2);
		plugin.getServer().getScheduler().runTaskLater(plugin, () -> {
			stare.cancel();
			var place = pastSelf.getLocation().add(0, 1, 0);
			pastSelf.remove();
			// only looks + sounds like one
			place.getWorld().spawnParticle(Particle.EXPLOSION_EMITTER, place, 1);
			place.getWorld().playSound(place, Sound.ENTITY_GENERIC_EXPLODE, SoundCategory.PLAYERS, 1, 1);
		}, STARE_TICKS);
	}

	// left or died = got away
	private void later(Player player, int ticks, Runnable run) {
		plugin.getServer().getScheduler().runTaskLater(plugin, () -> {
			if (player.isConnected() && !player.isDead()) run.run();
		}, ticks);
	}
}
