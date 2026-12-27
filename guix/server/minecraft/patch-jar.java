// changes plugin jars + datapack zips where neither config nor datapack can: java patch-jar.java <in> <out>
// fails when a new version doesnt have the exact code anymore
import java.lang.classfile.ClassFile;
import java.lang.classfile.ClassTransform;
import java.lang.classfile.CodeBuilder;
import java.lang.classfile.CodeElement;
import java.lang.classfile.instruction.InvokeInstruction;
import java.lang.constant.ClassDesc;
import java.lang.constant.ConstantDescs;
import java.lang.constant.MethodTypeDesc;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Pattern;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;
import java.util.zip.ZipOutputStream;

import static java.nio.charset.StandardCharsets.UTF_8;

class PatchJar {
	// true = replaced the call, false = call stays
	interface CallPatch {
		boolean apply(CodeBuilder code, String owner, String method);
	}

	record Patch(String className, String method, List<String> calls, CallPatch patch) {}

	static final ClassDesc ITEM = ClassDesc.of("org.bukkit.inventory.ItemStack");
	static final ClassDesc VALUED = ClassDesc.of("io.papermc.paper.datacomponent.DataComponentType$Valued");
	static final ClassDesc COST = ClassDesc.of("io.papermc.paper.registry.data.EnchantmentRegistryEntry$EnchantmentCost");

	static final ClassDesc PLAYER = ClassDesc.of("org.bukkit.entity.Player");
	static final ClassDesc UUID = ClassDesc.of("java.util.UUID");

	static final ClassDesc CONNECTION = ClassDesc.of("com.velocitypowered.proxy.connection.MinecraftConnection");
	static final ClassDesc ENCODER = ClassDesc.of("com.velocitypowered.proxy.protocol.netty.MinecraftEncoder");
	static final ClassDesc STATE = ClassDesc.of("com.velocitypowered.proxy.protocol.StateRegistry");
	static final ClassDesc CHANNEL = ClassDesc.of("io.netty.channel.Channel");
	static final ClassDesc PIPELINE = ClassDesc.of("io.netty.channel.ChannelPipeline");

	// max damage of the item, not of its material: matcha tools have their own
	static final Patch VEINMINER = new Patch("de/miraculixx/veinminer/VeinMinerEvent", "remainingDurability",
		List.of("getType", "getMaxDurability"), (code, owner, method) -> switch (owner + "." + method) {
			case "org/bukkit/inventory/ItemStack.getType" -> true;
			case "org/bukkit/Material.getMaxDurability" -> {
				code.getstatic(ClassDesc.of("io.papermc.paper.datacomponent.DataComponentTypes"), "MAX_DAMAGE", VALUED)
					.iconst_0()
					.invokestatic(ConstantDescs.CD_Integer, "valueOf", MethodTypeDesc.of(ConstantDescs.CD_Integer, ConstantDescs.CD_int))
					.invokevirtual(ITEM, "getDataOrDefault", MethodTypeDesc.of(ConstantDescs.CD_Object, VALUED, ConstantDescs.CD_Object))
					.checkcast(ConstantDescs.CD_Integer)
					.invokevirtual(ConstantDescs.CD_Integer, "intValue", MethodTypeDesc.of(ConstantDescs.CD_int));
				yield true;
			}
			default -> false;
		});

	// same costs for all vane enchantments, was weight 10 + 1 level. like strong in mc-server-pack.sh
	static final Patch VANE = new Patch("org/oddlama/vane/enchantments/CustomEnchantmentRegistry", "register$lambda$0",
		List.of("anvilCost", "weight", "minimumCost", "maximumCost"), (code, owner, method) -> {
			switch (method) {
				case "anvilCost" -> code.pop().loadConstant(4);
				case "weight" -> code.pop().loadConstant(2);
				case "minimumCost" -> cost(code, 20, 3);
				case "maximumCost" -> cost(code, 70, 0);
				default -> {}
			}
			return false;
		});

	// what velocity does itself after StartUpdate: chat waits until the client switched, else "unknown packet id" kicks it after /login
	static final Patch LOGIN = new Patch("icu/h2l/login/vServer/outpre/handler/bridge/OutPreClientBridgeSessionHandlerLogic",
		"releaseToVelocity$lambda$0", List.of("write", "flush"), (code, owner, method) -> {
			if (method.equals("flush")) {
				code.dup()
					.invokevirtual(CONNECTION, "getChannel", MethodTypeDesc.of(CHANNEL))
					.invokeinterface(CHANNEL, "pipeline", MethodTypeDesc.of(PIPELINE))
					.loadConstant(ENCODER)
					.invokeinterface(PIPELINE, "get", MethodTypeDesc.of(ClassDesc.of("io.netty.channel.ChannelHandler"), ConstantDescs.CD_Class))
					.checkcast(ENCODER)
					.getstatic(STATE, "CONFIG", STATE)
					.invokevirtual(ENCODER, "setState", MethodTypeDesc.of(ConstantDescs.CD_void, STATE))
					.dup()
					.invokevirtual(CONNECTION, "addPlayPacketQueueOutboundHandler", MethodTypeDesc.of(ConstantDescs.CD_void));
			}
			return false;
		});

	// /lay shows a fake player w/ random uuid, clients pick the default skin by uuid.hashCode() ∴ other skin every time.
	// own uuid w/ its halves swapped = different uuid, same hash. new GSit = maybe other version in the class name
	static final Patch LAY = new Patch("dev/geco/gsit/mcv/v26_3/model/Pose", "createNPC", List.of("randomUUID"),
		(code, owner, method) -> {
			if (!method.equals("randomUUID")) return false;
			code.new_(UUID).dup();
			for (var half : List.of("getLeastSignificantBits", "getMostSignificantBits"))
				code.aload(0)
					.getfield(ClassDesc.of("dev.geco.gsit.mcv.v26_3.model.Pose"), "seatPlayer", PLAYER)
					.invokeinterface(PLAYER, "getUniqueId", MethodTypeDesc.of(UUID))
					.invokevirtual(UUID, half, MethodTypeDesc.of(ConstantDescs.CD_long));
			code.invokespecial(UUID, "<init>", MethodTypeDesc.of(ConstantDescs.CD_void, ConstantDescs.CD_long, ConstantDescs.CD_long));
			return true;
		});

	// vane has a trowel + xp bottles (flask) ∴ no recipes or manual page. functions stay, jbt.main calls them
	static final String VANE_HAS = "data/jbt\\.(experience_flask|trowel)/(recipe/.+|advancement/(recipe[./].+|visible/.+))";
	static final Pattern VANE_HAS_PAGE = Pattern.compile(
		"\\{\\s*\"id\": \"jbt\\.(experience_flask|trowel):page/register\",\\s*\"required\": false\\s*\\},\\s*");

	static void cost(CodeBuilder code, int base, int perLevel) {
		code.pop().loadConstant(base).loadConstant(perLevel)
			.invokestatic(COST, "of", MethodTypeDesc.of(COST, ConstantDescs.CD_int, ConstantDescs.CD_int), true);
	}

	static byte[] patched(byte[] bytes, Patch patch) {
		var seen = new ArrayList<String>();
		var classFile = ClassFile.of();
		var result = classFile.transformClass(classFile.parse(bytes), ClassTransform.transformingMethodBodies(
			method -> method.methodName().equalsString(patch.method()),
			(CodeBuilder code, CodeElement element) -> {
				if (element instanceof InvokeInstruction call) {
					var name = call.name().stringValue();
					if (patch.calls().contains(name)) seen.add(name);
					if (patch.patch().apply(code, call.owner().asInternalName(), name)) return;
				}
				code.with(element);
			}));
		if (!seen.equals(patch.calls()))
			throw new IllegalStateException(patch.className() + "." + patch.method() + " calls " + seen + ", not " + patch.calls());
		return result;
	}

	static void main(String[] args) throws Exception {
		var patched = 0;
		var expected = 1;
		try (var in = new ZipFile(args[0]); var out = new ZipOutputStream(Files.newOutputStream(Path.of(args[1])))) {
			for (var entry : in.stream().toList()) {
				if (entry.getName().matches(VANE_HAS)) {
					patched++;
					continue;
				}
				var bytes = in.getInputStream(entry).readAllBytes();
				for (var patch : List.of(VEINMINER, VANE, LOGIN, LAY)) {
					if (!entry.getName().equals(patch.className() + ".class")) continue;
					bytes = patched(bytes, patch);
					patched++;
				}
				// ~3700 criteria per player every tick = 20% of the tick time. location = same check, once per second
				if (entry.getName().contains("data/mob_heads/advancement/collection/")) {
					var text = new String(bytes, UTF_8);
					var slower = text.replace("\"minecraft:tick\"", "\"minecraft:location\"");
					bytes = slower.getBytes(UTF_8);
					if (entry.getName().equals("data/mob_heads/advancement/collection/root.json") && !slower.equals(text)) patched++;
				}
				// 4 brick = 2 bricks (matcha) ∴ cutting 1 back into 4 = endless brick
				if (entry.getName().equals("data/universal_cutter/recipe/stonecutter/uncraft/brick.json")) {
					var text = new String(bytes, UTF_8);
					var fewer = text.replace("\"count\": 4", "\"count\": 2");
					bytes = fewer.getBytes(UTF_8);
					if (!fewer.equals(text)) patched++;
				}
				if (entry.getName().equals("data/jbt.main/tags/function/pages.json")) {
					var page = VANE_HAS_PAGE.matcher(new String(bytes, UTF_8));
					patched += page.results().count();
					bytes = page.replaceAll("").getBytes(UTF_8);
					expected = 14; // 3 + 9 files, 2 pages
				}
				var copy = new ZipEntry(entry.getName());
				copy.setTimeLocal(entry.getTimeLocal());
				out.putNextEntry(copy);
				out.write(bytes);
			}
		}
		if (patched != expected) throw new IllegalStateException(args[0] + ": patched " + patched + " things, not " + expected);
	}
}
