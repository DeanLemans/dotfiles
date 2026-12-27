import io.papermc.paper.event.player.AsyncChatEvent;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.regex.Pattern;
import java.util.stream.Stream;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.JoinConfiguration;
import net.kyori.adventure.text.event.ClickEvent;
import net.kyori.adventure.text.format.NamedTextColor;
import net.kyori.adventure.text.format.TextDecoration;
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerCommandPreprocessEvent;
import org.bukkit.plugin.Plugin;

// !status, !backup + !help in chat, !help also under /help. only who asked sees the answer
public final class ChatQuestions implements Listener {
	// server-status writes it
	private static final Path STATUS = Path.of("/run/server-status.txt");
	// whole page = 200+ lines, chat keeps 100 ∴ only what players care about
	private static final Pattern FOR_PLAYERS = Pattern.compile("(written|last backup:|minecraft [0-9]).*"
		+ "|(purpur|velocity) (running|starting|stopping|stopped|failing|unknown)");
	private final Plugin plugin;

	ChatQuestions(Plugin plugin) {
		this.plugin = plugin;
	}

	@EventHandler(ignoreCancelled = true)
	public void onChat(AsyncChatEvent event) {
		var player = event.getPlayer();
		Runnable answer = switch (PlainTextComponentSerializer.plainText().serialize(event.originalMessage())) {
			case "!help" -> () -> player.sendMessage(help());
			case "!status" -> () -> status().forEach(player::sendPlainMessage);
			case "!backup" -> () -> status().filter(line -> line.matches("(last backup|no status yet).*")).forEach(player::sendPlainMessage);
			default -> null;
		};
		// next tick ∴ under the question
		if (answer != null) plugin.getServer().getScheduler().runTask(plugin, answer);
	}

	// built in list of all commands stays, ours goes under it. /help <page or command> = only built in
	@EventHandler(ignoreCancelled = true)
	public void onHelp(PlayerCommandPreprocessEvent event) {
		if (event.getMessage().strip().equalsIgnoreCase("/help"))
			plugin.getServer().getScheduler().runTask(plugin, () -> event.getPlayer().sendMessage(help()));
	}

	// closed chat shows 10 lines ∴ not longer. click = types it for you
	private static Component help() {
		return Component.join(JoinConfiguration.newlines(),
			Component.text("THE LIST OF DE DEANSTE DEAN", NamedTextColor.GOLD),
			line("/finditem ", "find item in chests nearby"),
			line("/sort", "sorts inventory + backpack"),
			line("/graves list", "where your stuff is after dying"),
			line("/marry ", "marry someone, gives tp, home + shared backpack"),
			line("/skins", "pick a skin"),
			line("/goon", "shits crazy"),
			// same one as on join + quick actions key
			Component.text("CLICK HERE FOR THE FULL PAGE", NamedTextColor.AQUA, TextDecoration.UNDERLINED)
				.clickEvent(ClickEvent.showDialog(ServerTweaks.dialog("help"))));
	}

	private static Component line(String command, String what) {
		return Component.textOfChildren(
			Component.text(command.strip(), NamedTextColor.AQUA).clickEvent(ClickEvent.suggestCommand(command)),
			Component.text(" " + what));
	}

	private static Stream<String> status() {
		if (!Files.exists(STATUS)) return Stream.of("no status yet, its written every 10 min");
		try {
			return forPlayers(Files.readAllLines(STATUS));
		} catch (IOException exception) {
			throw new UncheckedIOException(exception);
		}
	}

	// chat has no fixed width ∴ squeeze columns
	static Stream<String> forPlayers(List<String> page) {
		return page.stream().map(line -> line.strip().replaceAll(" +", " ")).filter(FOR_PLAYERS.asMatchPredicate());
	}
}
