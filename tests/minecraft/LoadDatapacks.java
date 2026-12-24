import java.nio.file.Path;
import java.util.HashMap;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import net.minecraft.SharedConstants;
import net.minecraft.commands.Commands;
import net.minecraft.server.Bootstrap;
import net.minecraft.server.ReloadableServerResources;
import net.minecraft.server.WorldLoader;
import net.minecraft.server.packs.repository.ServerPacksSource;
import net.minecraft.server.permissions.LevelBasedPermissionSet;
import net.minecraft.util.context.ContextMap;
import net.minecraft.world.flag.FeatureFlags;
import net.minecraft.world.item.Item;
import net.minecraft.world.item.crafting.RecipeBookCategories;
import net.minecraft.world.item.crafting.RecipeHolder;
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
		// by name, like the server does w/ packs that are all new to the world
		var packs = repository.getAvailableIds().stream().filter(id -> id.startsWith("file/")).sorted();
		var order = Stream.concat(Stream.of("vanilla"), packs).toList();
		var data = new WorldDataConfiguration(new DataPackConfig(order, List.of()), FeatureFlags.DEFAULT_FLAGS);
		var config = new WorldLoader.InitConfig(new WorldLoader.PackConfig(repository, data, false, false),
			Commands.CommandSelection.DEDICATED, LevelBasedPermissionSet.GAMEMASTER);
		WorldLoader.load(config,
			context -> new WorldLoader.DataLoadOutput<>("", context.datapackDimensions()),
			(resources, server, registries, cookie) -> {
				server.updateComponentsAndStaticRegistryTags();
				findDupes(server);
				findLocked(server);
				return cookie;
			}, Runnable::run, Runnable::run).get();
		System.out.println("loaded " + repository.getSelectedIds().size() + " packs");
		System.exit(0);
	}

	// every item starts at price 1, a recipe makes its result as cheap as what goes in. price sinks to 0 = loop that makes items
	private static void findDupes(ReloadableServerResources server) {
		var prices = new HashMap<Item, Double>();
		var cheapest = new HashMap<Item, RecipeHolder<?>>();
		var changed = true;
		while (changed) {
			changed = false;
			for (var holder : server.getRecipeManager().getRecipes()) {
				var recipe = holder.value();
				var needs = recipe.placementInfo();
				if (needs.isImpossibleToPlace() || recipe.display().isEmpty()) continue;
				var result = recipe.display().getFirst().result().resolveForFirstStack(ContextMap.EMPTY);
				if (result.isEmpty()) continue;
				var cost = needs.slotsToIngredientIndex().intStream().filter(index -> index >= 0)
					.mapToDouble(index -> needs.ingredients().get(index).items()
						.mapToDouble(item -> prices.getOrDefault(item.value(), 1.0)).min().orElse(1)).sum() / result.getCount();
				if (cost >= prices.getOrDefault(result.getItem(), 1.0) * 0.999999) continue;
				prices.put(result.getItem(), cost);
				cheapest.put(result.getItem(), holder);
				if (cost > 1e-6) changed = true;
			}
		}
		prices.forEach((item, price) -> {
			if (price <= 1e-6) System.out.println("dupe: " + item + " w/ " + cheapest.get(item).id().identifier());
		});
	}

	// recipe book only shows what an advancement gave
	private static void findLocked(ReloadableServerResources server) {
		var unlocked = server.getAdvancements().getAllAdvancements().stream()
			.flatMap(advancement -> advancement.value().rewards().recipes().stream()).collect(Collectors.toSet());
		var noBook = Set.of(RecipeBookCategories.STONECUTTER, RecipeBookCategories.SMITHING, RecipeBookCategories.CAMPFIRE);
		for (var holder : server.getRecipeManager().getRecipes()) {
			var recipe = holder.value();
			// debug: needs a command block
			if (recipe.isSpecial() || noBook.contains(recipe.recipeBookCategory()) || holder.id().identifier().getNamespace().equals("debug")) continue;
			if (!unlocked.contains(holder.id())) System.out.println("locked: " + holder.id().identifier());
		}
	}
}
