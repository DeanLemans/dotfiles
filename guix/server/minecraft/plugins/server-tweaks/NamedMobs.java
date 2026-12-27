import io.papermc.paper.event.player.PlayerNameEntityEvent;
import java.time.LocalDate;
import net.kyori.adventure.text.Component;
import org.bukkit.Fluid;
import org.bukkit.Location;
import org.bukkit.Material;
import org.bukkit.block.BlockFace;
import org.bukkit.block.Sign;
import org.bukkit.block.sign.Side;
import org.bukkit.damage.DamageSource;
import org.bukkit.entity.Mob;
import org.bukkit.entity.Tameable;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.entity.EntityDeathEvent;
import org.bukkit.event.world.EntitiesLoadEvent;

// mob w/ name tag dies: name-tag-drops gives the tag back, grave (sign) is from here
public final class NamedMobs implements Listener {
	// ⚠ pack only drops w/ this, but since 3.0.1 it doesnt set it itself anymore. mobs named by packs dont get it
	private static final String NAMED = "name_tag_drops.custom_name";
	// flying ones: grave is on the ground, this far down
	private static final int MAX_FALL = 32;

	@EventHandler(priority = EventPriority.MONITOR, ignoreCancelled = true)
	public void onName(PlayerNameEntityEvent event) {
		event.getEntity().addScoreboardTag(NAMED);
	}

	// pets that had a name before this existed
	@EventHandler
	public void onLoad(EntitiesLoadEvent event) {
		for (var entity : event.getEntities())
			if (entity instanceof Tameable pet && pet.isTamed() && pet.customName() != null) pet.addScoreboardTag(NAMED);
	}

	@EventHandler(priority = EventPriority.MONITOR, ignoreCancelled = true)
	public void onDeath(EntityDeathEvent event) {
		// silenced ones have the tag, but no name
		if (event.getEntity() instanceof Mob mob && mob.customName() != null && mob.getScoreboardTags().contains(NAMED))
			dig(mob.getLocation(), mob.customName(), killer(event.getDamageSource()));
	}

	// no room = no grave, never replaces blocks somebody placed
	private static void dig(Location where, Component name, Component killer) {
		// half up ∵ on slabs, paths ETC they stand inside that block
		var block = where.add(0, 0.5, 0).getBlock();
		for (var fallen = 0; fallen < MAX_FALL && block.getRelative(BlockFace.DOWN).isReplaceable(); fallen++)
			block = block.getRelative(BlockFace.DOWN);
		var data = (org.bukkit.block.data.type.Sign) Material.PALE_OAK_SIGN.createBlockData();
		data.setWaterlogged(block.getWorld().getFluidData(block.getLocation()).getFluidType() == Fluid.WATER);
		if (!block.isReplaceable() || block.getType() == Material.LAVA || !block.canPlace(data)) return;
		block.setBlockData(data);
		var sign = (Sign) block.getState();
		var front = sign.getSide(Side.FRONT);
		front.line(0, Component.text("rip ").append(name));
		front.line(1, Component.text("killed by"));
		front.line(2, killer);
		front.line(3, Component.text(LocalDate.now().toString()));
		// cant be edited
		sign.setWaxed(true);
		sign.update();
	}

	// player, mob or what else it was: fall, drown, lava
	private static Component killer(DamageSource source) {
		var killer = source.getCausingEntity();
		return killer != null ? killer.name() : Component.text(source.getDamageType().getKey().getKey().replace('_', ' '));
	}
}
