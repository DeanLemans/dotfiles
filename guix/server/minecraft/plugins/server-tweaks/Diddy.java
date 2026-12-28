import com.mojang.brigadier.exceptions.CommandSyntaxException;
import io.papermc.paper.command.brigadier.BasicCommand;
import io.papermc.paper.command.brigadier.CommandSourceStack;
import java.time.Duration;
import java.util.Collection;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.event.ClickCallback;
import net.kyori.adventure.text.event.ClickEvent;
import net.kyori.adventure.text.format.NamedTextColor;
import net.kyori.adventure.text.format.TextDecoration;
import org.bukkit.NamespacedKey;
import org.bukkit.Particle;
import org.bukkit.attribute.Attribute;
import org.bukkit.attribute.AttributeModifier;
import org.bukkit.entity.Player;
import org.bukkit.plugin.Plugin;

// /diddy + /diddy <player>: covered in baby oil, others only when they accept. same limit as gooning
public final class Diddy implements BasicCommand {
	private static final int OILED_TICKS = 10 * ServerTweaks.SECOND;
	private static final int DRIP_TICKS = 4;
	// default 1 = normal ground, 0.05 = like ice
	private static final double LESS_FRICTION = -0.95;
	private static final ClickCallback.Options INVITE = ClickCallback.Options.builder().uses(1).lifetime(Duration.ofMinutes(1)).build();
	private final Plugin plugin;
	private final Goon goon;
	private final NamespacedKey babyOil;

	Diddy(Plugin plugin, Goon goon) {
		this.plugin = plugin;
		this.goon = goon;
		babyOil = new NamespacedKey(plugin, "baby_oil");
	}

	@Override
	public void execute(CommandSourceStack source, String[] arguments) throws CommandSyntaxException {
		var player = source.getPlayerOrThrow();
		var guest = arguments.length == 0 ? player : ServerTweaks.findOnline(player, arguments[0]);
		if (guest == null) return;
		if (guest.equals(player)) {
			if (goon.announce(player, " is throwing a diddy party!")) oil(player);
		} else if (goon.announce(player, " invited " + guest.getName() + " to a diddy party!")) invite(guest);
	}

	private void invite(Player guest) {
		var accept = ClickEvent.callback(clicked -> {
			ServerTweaks.announce(guest, " joined the diddy party!");
			oil(guest);
		}, INVITE);
		guest.sendMessage(Component.text("click here to join the diddy party, ignore it = nothing happens", NamedTextColor.AQUA, TextDecoration.UNDERLINED)
			.clickEvent(accept));
	}

	@Override
	public Collection<String> suggest(CommandSourceStack source, String[] arguments) {
		return ServerTweaks.suggestPlayers(plugin.getServer(), arguments);
	}

	private void oil(Player guest) {
		var friction = guest.getAttribute(Attribute.FRICTION_MODIFIER);
		if (friction.getModifier(babyOil) != null) return;
		// transient = also gone after leaving
		friction.addTransientModifier(new AttributeModifier(babyOil, LESS_FRICTION, AttributeModifier.Operation.ADD_NUMBER));
		guest.sendMessage(Component.text("you are covered in baby oil", NamedTextColor.YELLOW));
		var drip = plugin.getServer().getScheduler().runTaskTimer(plugin, () ->
			guest.getWorld().spawnParticle(Particle.FALLING_HONEY, guest.getLocation().add(0, 1, 0), 10, 0.25, 0.5, 0.25), 0, DRIP_TICKS);
		plugin.getServer().getScheduler().runTaskLater(plugin, () -> {
			drip.cancel();
			friction.removeModifier(babyOil);
		}, OILED_TICKS);
	}
}
