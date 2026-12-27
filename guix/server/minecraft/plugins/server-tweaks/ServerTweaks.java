import io.papermc.paper.dialog.Dialog;
import io.papermc.paper.registry.RegistryAccess;
import io.papermc.paper.registry.RegistryKey;
import java.util.List;
import java.util.Locale;
import java.util.function.Consumer;
import java.util.stream.Stream;
import net.kyori.adventure.key.Key;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.Material;
import org.bukkit.Server;
import org.bukkit.attribute.Attribute;
import org.bukkit.entity.Player;
import org.bukkit.event.Listener;
import org.bukkit.inventory.ItemStack;
import org.bukkit.plugin.java.JavaPlugin;
import org.bukkit.potion.PotionEffect;
import org.bukkit.potion.PotionEffectType;

// everything a datapack cant do or only w/ a loop. own commands + slow healing are here, rest has its own file
public final class ServerTweaks extends JavaPlugin {
	static final int SECOND = 20;
	// blocks a name tag is seen from, vanilla
	private static final int NAME_TAG_DISTANCE = 64;
	// cooldown, w/ own name ∴ item stays usable
	private static final Key ITEM_FRAME = Key.key("server_tweaks", "item_frame");

	@Override
	public void onEnable() {
		var totem = new InventoryTotem(this);
		var goon = new Goon(this);
		var epstein = new Epstein(goon);
		for (var listener : List.of(totem, goon, epstein, new Repair(), new AdminTag(this), new ChatQuestions(this), new AfkVote(this),
			new ImageSize(this), new OwnersManual(), new DeathScroll(), new NamedMobs()))
			getServer().getPluginManager().registerEvents(listener, this);
		command("sort", "sorts your inventory + backpack, hotbar stays", Sort::sort);
		command("totem", "totems work anywhere in your inventory, on/off", totem::toggle);
		command("hidename", "hides your name tag, on/off", ServerTweaks::hideName);
		command("ownersmanual", "book about the build tools", OwnersManual::give);
		command("giveownhead", "your own head, 1 per day", OwnHead::give);
		command("itemframe", "free item frame", ServerTweaks::giveItemFrame);
		triggerCommand("findstation", "shows workstation of villager within 5 blocks", "vwh_findStation");
		triggerCommand("namecolor", "pick color of your name in chat", "color");
		triggerCommand("updateitem", "old matcha item in your hand gets its newest version", "update_item");
		registerCommand("goon", "shits crazy, /goon <player> = to them, /goon johnpork = buff", goon);
		registerCommand("diddy", "baby oil, /diddy <player> = for them", new Diddy(this, goon));
		command("epstein", "releases the files, watch out after", epstein::release);
		registerCommand("pray", "/pray <player>, most prayers = struck by lightning", new Pray(this));
		registerCommand("johnpork", "john pork is calling", (source, arguments) -> {
			var player = source.getPlayerOrThrow();
			showDialog(player, "pork");
			// clicked "he is calling..." (welcome:commands)
			if (List.of(arguments).equals(List.of("answer"))) goon.goonToJohnPork(player);
		});
		getServer().getScheduler().runTaskTimer(this, this::heal, 45 * SECOND, 45 * SECOND);
	}

	private void command(String name, String description, Consumer<Player> run) {
		registerCommand(name, description, (source, arguments) -> run.accept(source.getPlayerOrThrow()));
	}

	// same as /trigger, thats the only way packs can have commands
	private void triggerCommand(String name, String description, String objective) {
		command(name, description, player ->
			getServer().getScoreboardManager().getMainScoreboard().getObjective(objective).getScoreFor(player).setScore(1));
	}

	// of the welcome pack, data/welcome/dialog
	static void showDialog(Player player, String name) {
		player.showDialog(dialog(name));
	}

	static Dialog dialog(String name) {
		return RegistryAccess.registryAccess().getRegistry(RegistryKey.DIALOG).getOrThrow(Key.key("welcome", name));
	}

	static void announce(Player player, String what) {
		player.getServer().broadcast(Component.textOfChildren(player.teamDisplayName(), Component.text(what, NamedTextColor.YELLOW)));
	}

	// null = told them
	static Player findOnline(Player asking, String name) {
		var found = asking.getServer().getPlayerExact(name);
		if (found == null) asking.sendMessage(Component.text(name + " isnt online", NamedTextColor.RED));
		return found;
	}

	// 1st argument = online player or one of others
	static List<String> suggestPlayers(Server server, String[] arguments, String... others) {
		if (arguments.length > 1) return List.of();
		var typed = Stream.of(arguments).findFirst().orElse("").toLowerCase(Locale.ROOT);
		return Stream.concat(server.getOnlinePlayers().stream().map(Player::getName), Stream.of(others))
			.filter(name -> name.toLowerCase(Locale.ROOT).startsWith(typed)).toList();
	}

	private static void giveItemFrame(Player player) {
		var left = player.getCooldown(ITEM_FRAME);
		if (left > 0) {
			player.sendMessage(Component.text("next one in " + (left / SECOND + 1) + " seconds", NamedTextColor.RED));
			return;
		}
		player.setCooldown(ITEM_FRAME, 10 * SECOND);
		player.give(ItemStack.of(Material.ITEM_FRAME));
	}

	// 1 heart per 1.5 minutes, food is way faster. afk = player-idle-timeout in server.properties
	private void heal() {
		for (var player : getServer().getOnlinePlayers())
			// = half a heart
			if (!player.isAfk()) player.addPotionEffect(new PotionEffect(PotionEffectType.REGENERATION, 3 * SECOND, 0, false, false));
	}

	// attribute ∵ teams are taken by name_colors. base ∵ modifiers are gone after dying
	private static void hideName(Player player) {
		var distance = player.getAttribute(Attribute.NAME_TAG_DISTANCE);
		var hidden = distance.getBaseValue() == 0;
		distance.setBaseValue(hidden ? NAME_TAG_DISTANCE : 0);
		player.sendMessage(Component.text(hidden ? "name tag is visible again" : "name tag is hidden, same button shows it again",
			NamedTextColor.YELLOW));
	}
}
