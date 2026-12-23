import com.google.inject.Inject;
import com.velocitypowered.api.event.Subscribe;
import com.velocitypowered.api.event.player.PlayerResourcePackStatusEvent;
import com.velocitypowered.api.event.player.ServerResourcePackSendEvent;
import com.velocitypowered.api.plugin.annotation.DataDirectory;
import com.velocitypowered.api.proxy.Player;
import com.velocitypowered.api.proxy.ProxyServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.TimeUnit;
import java.util.stream.Stream;
import org.slf4j.Logger;

// same resource pack on every url in urls.txt: first the host the player joined with, then in order. download failed = next one
public final class PackFallback {
	private final ProxyServer proxy;
	private final Logger logger;
	private final List<String> urls;

	@Inject
	public PackFallback(ProxyServer proxy, Logger logger, @DataDirectory Path directory) throws IOException {
		this.proxy = proxy;
		this.logger = logger;
		urls = Files.readAllLines(directory.resolve("urls.txt"));
	}

	private List<String> urlsFor(Player player) {
		var joined = player.getVirtualHost().map(InetSocketAddress::getHostString).orElse("");
		var first = urls.stream().filter(url -> URI.create(url).getHost().equalsIgnoreCase(joined)).findFirst();
		return Stream.concat(first.stream(), urls.stream()).distinct().toList();
	}

	@Subscribe
	public void onSend(ServerResourcePackSendEvent event) {
		var pack = event.getReceivedResourcePack();
		if (!urls.contains(pack.getUrl())) return;
		event.setProvidedResourcePack(pack.asBuilder(urlsFor(event.getServerConnection().getPlayer()).getFirst()).build());
	}

	@Subscribe
	public void onStatus(PlayerResourcePackStatusEvent event) {
		var player = event.getPlayer();
		var pack = event.getPackInfo();
		if (pack == null || !urls.contains(pack.getUrl())) return;
		switch (event.getStatus()) {
			case FAILED_DOWNLOAD, INVALID_URL -> {}
			default -> { return; }
		}
		var order = urlsFor(player);
		var next = order.indexOf(pack.getUrl()) + 1;
		logger.warn("{}: {} from {}", player.getUsername(), event.getStatus(), pack.getUrl());
		if (next == order.size()) return;
		// velocity is still handling the failed one, right away = sent twice
		proxy.getScheduler().buildTask(this, () -> {
			if (player.isActive()) player.sendResourcePackOffer(pack.asBuilder(order.get(next)).build());
		}).delay(1, TimeUnit.SECONDS).schedule();
	}
}
