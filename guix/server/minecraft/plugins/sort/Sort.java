import java.util.Comparator;
import java.util.stream.Stream;
import org.bukkit.Bukkit;
import org.bukkit.command.Command;
import org.bukkit.command.CommandSender;
import org.bukkit.entity.Player;
import org.bukkit.inventory.ItemStack;
import org.bukkit.plugin.java.JavaPlugin;

// /sort: inventory + backpack. hotbar, armor + offhand stay
public final class Sort extends JavaPlugin {
	private static final int FIRST = 9;
	private static final int SLOTS = 27;

	@Override
	public boolean onCommand(CommandSender sender, Command command, String label, String[] arguments) {
		if (!(sender instanceof Player player)) return false;
		var inventory = player.getInventory();
		var items = new ItemStack[SLOTS];
		for (var slot = 0; slot < SLOTS; slot++) items[slot] = inventory.getItem(FIRST + slot);
		var sorted = sort(items);
		for (var slot = 0; slot < SLOTS; slot++) inventory.setItem(FIRST + slot, sorted[slot]);
		return player.performCommand("backpack sort");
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
