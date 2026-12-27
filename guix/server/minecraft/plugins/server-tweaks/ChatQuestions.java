import io.papermc.paper.event.player.AsyncChatEvent;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.regex.Pattern;
import java.util.stream.Stream;
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.plugin.Plugin;

// !status, !backup + !help in chat, only who asked sees the answer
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
			// same dialog as on join + quick actions key
			case "!help" -> () -> ServerTweaks.showDialog(player, "help");
			case "!status" -> () -> status().forEach(player::sendPlainMessage);
			case "!backup" -> () -> status().filter(line -> line.matches("(last backup|no status yet).*")).forEach(player::sendPlainMessage);
			default -> null;
		};
		// next tick ∴ under the question
		if (answer != null) plugin.getServer().getScheduler().runTask(plugin, answer);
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
