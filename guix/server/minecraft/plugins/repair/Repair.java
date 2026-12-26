import io.papermc.paper.datacomponent.DataComponentTypes;
import java.util.stream.Stream;
import org.bukkit.NamespacedKey;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.block.CrafterCraftEvent;
import org.bukkit.event.inventory.PrepareItemCraftEvent;
import org.bukkit.inventory.ItemStack;
import org.bukkit.plugin.java.JavaPlugin;

// 2 damaged tools in crafting table: vanillas recipe makes a new plain item, matchas steel pickaxe would become a stone one
// ∴ keeps the first item, only durability + enchantments (curses stay) come from vanilla
public final class Repair extends JavaPlugin implements Listener {
	private static final NamespacedKey RECIPE = NamespacedKey.minecraft("repair_item");

	@Override
	public void onEnable() {
		getServer().getPluginManager().registerEvents(this, this);
	}

	@EventHandler
	public void onPrepare(PrepareItemCraftEvent event) {
		if (!event.isRepair()) return;
		var inventory = event.getInventory();
		var tools = Stream.of(inventory.getMatrix()).filter(item -> item != null && !item.isEmpty()).toList();
		inventory.setResult(repair(tools.get(0), tools.get(1), inventory.getResult()));
	}

	// crafter has no event w/ its items
	@EventHandler
	public void onCrafter(CrafterCraftEvent event) {
		if (event.getRecipe().getKey().equals(RECIPE)) event.setCancelled(true);
	}

	static ItemStack repair(ItemStack first, ItemStack second, ItemStack vanilla) {
		// steel + stone are the same item to vanilla, only model is different
		if (!first.getData(DataComponentTypes.ITEM_MODEL).equals(second.getData(DataComponentTypes.ITEM_MODEL))) return null;
		var repaired = first.clone();
		repaired.setData(DataComponentTypes.MAX_DAMAGE, vanilla.getData(DataComponentTypes.MAX_DAMAGE));
		repaired.setData(DataComponentTypes.DAMAGE, vanilla.getData(DataComponentTypes.DAMAGE));
		repaired.setData(DataComponentTypes.ENCHANTMENTS, vanilla.getData(DataComponentTypes.ENCHANTMENTS));
		return repaired;
	}
}
