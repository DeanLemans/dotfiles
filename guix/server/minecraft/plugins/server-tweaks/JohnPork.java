import com.mojang.brigadier.exceptions.CommandSyntaxException;
import io.papermc.paper.command.brigadier.BasicCommand;
import io.papermc.paper.command.brigadier.CommandSourceStack;
import io.papermc.paper.dialog.Dialog;
import io.papermc.paper.registry.data.dialog.ActionButton;
import io.papermc.paper.registry.data.dialog.DialogBase;
import io.papermc.paper.registry.data.dialog.action.DialogAction;
import io.papermc.paper.registry.data.dialog.type.DialogType;
import java.util.Arrays;
import java.util.Collection;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.ThreadLocalRandom;
import net.kyori.adventure.key.Key;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.event.ClickEvent;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.Material;
import org.bukkit.Sound;
import org.bukkit.SoundCategory;
import org.bukkit.entity.Player;
import org.bukkit.plugin.Plugin;
import org.bukkit.potion.PotionEffect;
import org.bukkit.potion.PotionEffectType;

// /johnpork = his page (welcome:pork), its buttons run the rest
public final class JohnPork implements BasicCommand {
	private static final List<String> ACTIONS = List.of("answer", "call", "sacrifice", "top");
	private static final Key CALL = Key.key("server_tweaks", "john_pork_call");
	private static final int CALL_WAIT_MINUTES = 2;
	private static final int BUFF_TICKS = 60 * ServerTweaks.SECOND;
	// 1 in this many sacrifices = lightning
	private static final int OFFENDED = 10;
	private static final List<PotionEffectType> BUFFS = List.of(PotionEffectType.STRENGTH, PotionEffectType.HASTE,
		PotionEffectType.RESISTANCE, PotionEffectType.FIRE_RESISTANCE, PotionEffectType.NIGHT_VISION, PotionEffectType.WATER_BREATHING);
	private static final int TOP = 5;
	private static final String WORSHIPPERS = "john-pork-worshippers";
	private final Plugin plugin;
	private final Goon goon;

	JohnPork(Plugin plugin, Goon goon) {
		this.plugin = plugin;
		this.goon = goon;
	}

	@Override
	public void execute(CommandSourceStack source, String[] arguments) throws CommandSyntaxException {
		var player = source.getPlayerOrThrow();
		switch (arguments.length == 0 ? "" : arguments[0]) {
			// "he is calling..." in chat (welcome:commands)
			case "answer" -> {
				ServerTweaks.showDialog(player, "pork");
				goon.goonToJohnPork(player);
			}
			case "call" -> {
				if (arguments.length == 1) pickFriend(player);
				else call(player, arguments[1]);
			}
			case "sacrifice" -> sacrifice(player);
			case "top" -> showTop(player);
			default -> ServerTweaks.showDialog(player, "pork");
		}
	}

	@Override
	public Collection<String> suggest(CommandSourceStack source, String[] arguments) {
		if (arguments.length == 2 && arguments[0].equals("call"))
			return ServerTweaks.suggestPlayers(plugin.getServer(), Arrays.copyOfRange(arguments, 1, 2));
		if (arguments.length > 1) return List.of();
		var typed = arguments.length == 0 ? "" : arguments[0];
		return ACTIONS.stream().filter(action -> action.startsWith(typed)).toList();
	}

	// who is online changes ∴ made here, not in the pack
	private void pickFriend(Player player) {
		var friends = plugin.getServer().getOnlinePlayers().stream().filter(friend -> !friend.equals(player))
			.map(friend -> button(friend.getName(), "johnpork call " + friend.getName())).toList();
		if (friends.isEmpty()) {
			player.sendMessage(Component.text("nobody else is online", NamedTextColor.RED));
			return;
		}
		player.showDialog(Dialog.create(factory -> factory.empty()
			.base(DialogBase.builder(Component.text("who should john pork call?")).build())
			.type(DialogType.multiAction(friends, button("back", "johnpork"), 2))));
	}

	private static ActionButton button(String label, String command) {
		return ActionButton.builder(Component.text(label)).width(120).action(DialogAction.staticAction(ClickEvent.runCommand(command))).build();
	}

	private static void call(Player player, String name) {
		var friend = ServerTweaks.findOnline(player, name);
		if (friend == null) return;
		var left = player.getCooldown(CALL);
		if (left > 0) {
			player.sendMessage(Component.text("john pork is busy, call again in " + (left / ServerTweaks.SECOND + 1) + " seconds", NamedTextColor.RED));
			return;
		}
		player.setCooldown(CALL, CALL_WAIT_MINUTES * 60 * ServerTweaks.SECOND);
		friend.sendMessage(Component.textOfChildren(player.teamDisplayName(), Component.text(" sent john pork to you!", NamedTextColor.YELLOW)));
		friend.playSound(friend.getLocation(), Sound.ENTITY_PIG_AMBIENT, SoundCategory.PLAYERS, 1, 1);
		ServerTweaks.showDialog(friend, "pork");
		player.sendMessage(Component.text("john pork is calling " + friend.getName(), NamedTextColor.YELLOW));
	}

	private static void sacrifice(Player player) {
		var inventory = player.getInventory();
		// by type ∵ matchas porkchops have other data than vanilla ones
		var slot = inventory.first(Material.COOKED_PORKCHOP);
		if (slot < 0) {
			player.sendMessage(Component.text("john pork wants a cooked porkchop, you have none", NamedTextColor.RED));
			return;
		}
		inventory.setItem(slot, inventory.getItem(slot).subtract());
		var random = ThreadLocalRandom.current();
		if (random.nextInt(OFFENDED) == 0) {
			ServerTweaks.announce(player, " offended john pork with a porkchop!");
			Pray.strike(player);
			return;
		}
		var buff = BUFFS.get(random.nextInt(BUFFS.size()));
		player.addPotionEffect(new PotionEffect(buff, BUFF_TICKS, 0));
		player.getWorld().playSound(player.getLocation(), Sound.ENTITY_PIG_AMBIENT, SoundCategory.PLAYERS, 1, 1);
		player.sendMessage(Component.textOfChildren(Component.text("john pork ate his cousin + gives you "), Component.translatable(buff))
			.color(NamedTextColor.YELLOW));
	}

	// only goons that gave the buff ∴ spamming doesnt help
	static void countWorship(Plugin plugin, Player player) {
		var path = WORSHIPPERS + "." + player.getUniqueId();
		plugin.getConfig().set(path, plugin.getConfig().getInt(path) + 1);
		plugin.saveConfig();
	}

	private void showTop(Player player) {
		var counts = plugin.getConfig().getConfigurationSection(WORSHIPPERS);
		if (counts == null) {
			player.sendMessage(Component.text("nobody gooned to john pork yet, be the first", NamedTextColor.YELLOW));
			return;
		}
		player.sendMessage(Component.text("top worshippers of john pork", NamedTextColor.GOLD));
		counts.getKeys(false).stream()
			.sorted((one, other) -> Integer.compare(counts.getInt(other), counts.getInt(one))).limit(TOP)
			.forEach(id -> player.sendMessage(Component.text(
				plugin.getServer().getOfflinePlayer(UUID.fromString(id)).getName() + ": " + counts.getInt(id), NamedTextColor.YELLOW)));
	}
}
