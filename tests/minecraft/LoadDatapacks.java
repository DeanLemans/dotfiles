import java.nio.file.Path;
import java.util.List;
import java.util.stream.Stream;
import net.minecraft.SharedConstants;
import net.minecraft.commands.Commands;
import net.minecraft.server.Bootstrap;
import net.minecraft.server.WorldLoader;
import net.minecraft.server.packs.repository.ServerPacksSource;
import net.minecraft.server.permissions.LevelBasedPermissionSet;
import net.minecraft.world.flag.FeatureFlags;
import net.minecraft.world.level.DataPackConfig;
import net.minecraft.world.level.WorldDataConfiguration;
import net.minecraft.world.level.validation.DirectoryValidator;

// loads a datapacks folder like the server does at start, w/o a world. broken registry = exception, rest only gets logged
class LoadDatapacks {
	static void main(String[] args) throws Exception {
		SharedConstants.tryDetectVersion();
		Bootstrap.bootStrap();
		var repository = ServerPacksSource.createPackRepository(Path.of(args[0]), new DirectoryValidator(path -> true));
		repository.reload();
		// sorted by name, own pack last
		var packs = repository.getAvailableIds().stream()
			.filter(id -> id.startsWith("file/") && !id.equals("file/server")).sorted();
		var order = Stream.of(Stream.of("vanilla"), packs, Stream.of("file/server")).flatMap(ids -> ids).toList();
		var data = new WorldDataConfiguration(new DataPackConfig(order, List.of()), FeatureFlags.DEFAULT_FLAGS);
		var config = new WorldLoader.InitConfig(new WorldLoader.PackConfig(repository, data, false, false),
			Commands.CommandSelection.DEDICATED, LevelBasedPermissionSet.GAMEMASTER);
		WorldLoader.load(config,
			context -> new WorldLoader.DataLoadOutput<>("", context.datapackDimensions()),
			(resources, server, registries, cookie) -> {
				server.updateComponentsAndStaticRegistryTags();
				return cookie;
			}, Runnable::run, Runnable::run).get();
		System.out.println("loaded " + repository.getSelectedIds().size() + " packs");
		System.exit(0);
	}
}
