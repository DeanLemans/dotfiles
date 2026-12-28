import io.papermc.paper.datacomponent.DataComponentTypes;
import java.util.Set;
import org.bukkit.Material;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.entity.EntityRegainHealthEvent.RegainReason;
import org.bukkit.event.player.PlayerItemConsumeEvent;

// matcha turned healing from hunger off + only gives its own food healing ∴ raw food did nothing. carrots are matchas, half a heart
final class RawFood implements Listener {
	private static final Set<Material> RAW = Set.of(Material.BEEF, Material.PORKCHOP, Material.CHICKEN, Material.MUTTON,
		Material.RABBIT, Material.COD, Material.SALMON, Material.TROPICAL_FISH, Material.POTATO);
	private static final double QUARTER_HEART = 0.5;

	@EventHandler(priority = EventPriority.MONITOR, ignoreCancelled = true)
	public void onEat(PlayerItemConsumeEvent event) {
		var food = event.getItem();
		// own consumable = special item of matcha, heals by itself
		if (!RAW.contains(food.getType()) || food.isDataOverridden(DataComponentTypes.CONSUMABLE)) return;
		event.getPlayer().heal(QUARTER_HEART, RegainReason.EATING);
	}
}
