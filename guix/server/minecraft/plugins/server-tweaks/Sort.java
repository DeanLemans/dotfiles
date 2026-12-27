import java.util.Comparator;
import java.util.stream.Stream;
import org.bukkit.Bukkit;
import org.bukkit.entity.Player;
import org.bukkit.inventory.ItemStack;

// /sort: inventory + backpack. hotbar, armor + offhand stay
final class Sort {
	private static final int FIRST = 9;
	private static final int SLOTS = 27;

	static void sort(Player player) {
		var inventory = player.getInventory();
		var items = new ItemStack[SLOTS];
		for (var slot = 0; slot < SLOTS; slot++) items[slot] = inventory.getItem(FIRST + slot);
		var sorted = sort(items);
		for (var slot = 0; slot < SLOTS; slot++) inventory.setItem(FIRST + slot, sorted[slot]);
		player.performCommand("backpack sort");
	}

	static ItemStack[] sort(ItemStack[] items) {
		// clones ∵ addItem changes amounts of what it gets
		var ordered = Stream.of(items).filter(item -> item != null && !item.isEmpty()).map(ItemStack::clone)
			.sorted(Comparator.comparing(ItemStack::getType).thenComparing(item -> item.getItemMeta().getAsComponentString()))
			.toArray(ItemStack[]::new);
		// addItem also fills up half stacks
		var target = Bukkit.createInventory(null, SLOTS);
		if (!target.addItem(ordered).isEmpty()) throw new IllegalStateException("sorted items dont fit, inventory stays as it was");
		return target.getContents();
	}
}
