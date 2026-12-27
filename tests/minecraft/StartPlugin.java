import io.papermc.paper.plugin.configuration.PluginMeta;
import io.papermc.paper.plugin.provider.classloader.ConfiguredPluginClassLoader;
import io.papermc.paper.plugin.provider.classloader.PluginClassLoaderGroup;
import java.io.File;
import java.io.FileReader;
import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.net.URL;
import java.net.URLClassLoader;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.logging.Logger;
import net.minecraft.SharedConstants;
import net.minecraft.server.Bootstrap;
import org.bukkit.Bukkit;
import org.bukkit.Server;
import org.bukkit.plugin.PluginDescriptionFile;
import org.bukkit.plugin.java.JavaPlugin;

// runs the real onEnable of a plugin w/ the real server code, but no running server or world: thats fake. crash = exception
// args: compiled classes, plugin.yml, folder w/ <plugin>/config.yml of other plugins
public class StartPlugin {
	// fake things only give more fake things. no interface = null, ∴ also getConfig() of other plugins, like imageframe does
	static Object fake(Class<?> type, File plugins) {
		InvocationHandler answer = (self, method, arguments) -> switch (method.getName()) {
			case "getDataFolder" -> plugins;
			// each plugin has its own folder
			case "getPlugin" -> fake(method.getReturnType(), new File(plugins, (String) arguments[0]));
			case "hashCode" -> System.identityHashCode(self);
			case "equals" -> self == arguments[0];
			case "toString", "getName", "getVersion", "getBukkitVersion" -> "fake " + type.getSimpleName();
			default -> answer(method, plugins);
		};
		return Proxy.newProxyInstance(type.getClassLoader(), new Class<?>[] {type}, answer);
	}

	private static Object answer(Method method, File plugins) {
		var type = method.getReturnType();
		if (type == boolean.class) return false;
		if (type == long.class) return 0L;
		if (type == double.class) return 0D;
		if (type == float.class) return 0F;
		if (type.isPrimitive() && type != void.class) return 0;
		if (type.isAssignableFrom(List.class) && type != Object.class) return List.of();
		if (type == Set.class) return Set.of();
		if (type == Map.class) return Map.of();
		return type.isInterface() ? fake(type, plugins) : null;
	}

	// JavaPlugin only wants to be made by one of these
	static final class Loader extends URLClassLoader implements ConfiguredPluginClassLoader {
		private final PluginDescriptionFile description;
		private final Server server;
		private final File data;

		Loader(File classes, PluginDescriptionFile description, Server server, File data) throws Exception {
			super(new URL[] {classes.toURI().toURL()}, StartPlugin.class.getClassLoader());
			this.description = description;
			this.server = server;
			this.data = data;
		}

		@Override
		public void init(JavaPlugin plugin) {
			plugin.init(server, description, data, data, this, description, Logger.getLogger(description.getName()));
		}

		@Override
		public PluginMeta getConfiguration() {
			return description;
		}

		@Override
		public Class<?> loadClass(String name, boolean resolve, boolean global, boolean libraries) throws ClassNotFoundException {
			return loadClass(name, resolve);
		}

		@Override
		public JavaPlugin getPlugin() {
			return null;
		}

		@Override
		public PluginClassLoaderGroup getGroup() {
			return null;
		}
	}

	public static void main(String[] args) throws Exception {
		// bootstrap puts a logger in front of both
		var out = System.out;
		var errors = System.err;
		try {
			start(args);
			out.println("started");
		} catch (Throwable problem) {
			problem.printStackTrace(errors);
		}
		// jline keeps a thread
		System.exit(0);
	}

	private static void start(String[] args) throws Exception {
		SharedConstants.tryDetectVersion();
		Bootstrap.bootStrap();
		var plugins = new File(args[2]);
		var description = new PluginDescriptionFile(new FileReader(args[1]));
		var server = (Server) fake(Server.class, plugins);
		// setServer() also logs the build
		var field = Bukkit.class.getDeclaredField("server");
		field.setAccessible(true);
		field.set(null, server);
		var loader = new Loader(new File(args[0]), description, server, new File(plugins, description.getName()));
		var plugin = (JavaPlugin) loader.loadClass(description.getMain()).getDeclaredConstructor().newInstance();
		plugin.onEnable();
	}
}
