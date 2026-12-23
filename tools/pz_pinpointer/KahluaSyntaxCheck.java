import java.io.BufferedInputStream;
import java.io.FileInputStream;
import java.io.InputStream;
import java.lang.reflect.Field;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.nio.file.FileVisitResult;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.SimpleFileVisitor;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * Headless Project Zomboid Kahlua2 bytecode syntax checker.
 * Compiles every .lua file using PZ's exact se.krka.kahlua.luaj.compiler.LuaCompiler
 * via reflection so javac 17 can compile it while PZ's bundled JRE (Java 25+) runs it.
 */
public final class KahluaSyntaxCheck {
    private static final int LOCAL_WARN_LIMIT = 180;
    private static final int UPVALUE_WARN_LIMIT = 50;

    private static String jsonEscape(String value) {
        if (value == null) return "";
        StringBuilder sb = new StringBuilder(value.length() + 16);
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            switch (c) {
                case '\\': sb.append("\\\\"); break;
                case '"': sb.append("\\\""); break;
                case '\n': sb.append("\\n"); break;
                case '\r': sb.append("\\r"); break;
                case '\t': sb.append("\\t"); break;
                default:
                    if (c < 0x20) {
                        sb.append(String.format("\\u%04x", (int) c));
                    } else {
                        sb.append(c);
                    }
            }
        }
        return sb.toString();
    }

    private static boolean shouldSkip(Path rel) {
        for (Path part : rel) {
            String name = part.toString();
            if (name.equals(".git") || name.equals("__pycache__") || name.equals(".cache")
                || name.equals("node_modules")) {
                return true;
            }
        }
        return false;
    }

    private static List<Path> collectLuaFiles(List<Path> targets) throws Exception {
        List<Path> files = new ArrayList<>();
        for (Path target : targets) {
            if (!Files.exists(target)) continue;
            if (Files.isRegularFile(target)) {
                if (target.toString().endsWith(".lua")) files.add(target);
                continue;
            }
            Files.walkFileTree(target, new SimpleFileVisitor<Path>() {
                @Override
                public FileVisitResult preVisitDirectory(Path dir, BasicFileAttributes attrs) {
                    if (!dir.equals(target) && shouldSkip(target.relativize(dir))) {
                        return FileVisitResult.SKIP_SUBTREE;
                    }
                    return FileVisitResult.CONTINUE;
                }

                @Override
                public FileVisitResult visitFile(Path file, BasicFileAttributes attrs) {
                    String name = file.getFileName().toString();
                    if (name.endsWith(".lua")) files.add(file);
                    return FileVisitResult.CONTINUE;
                }
            });
        }
        Collections.sort(files);
        return files;
    }

    public static void main(String[] args) throws Exception {
        boolean jsonMode = false;
        List<Path> targets = new ArrayList<>();
        for (String arg : args) {
            if (arg.equals("--json")) {
                jsonMode = true;
            } else {
                targets.add(Paths.get(arg));
            }
        }
        if (targets.isEmpty()) {
            System.err.println("Usage: KahluaSyntaxCheck [--json] <dir-or-file>...");
            System.exit(2);
        }

        Class<?> compilerClass = Class.forName("se.krka.kahlua.luaj.compiler.LuaCompiler");
        Class<?> kahluaTableClass = Class.forName("se.krka.kahlua.vm.KahluaTable");
        Method loadis = compilerClass.getMethod("loadis", InputStream.class, String.class, kahluaTableClass);

        List<Path> luaFiles = collectLuaFiles(targets);
        int scanned = 0;
        int failed = 0;
        int warned = 0;
        StringBuilder errorsJson = new StringBuilder();
        StringBuilder warningsJson = new StringBuilder();

        for (Path file : luaFiles) {
            scanned++;
            String display = file.toString();
            try (InputStream in = new BufferedInputStream(new FileInputStream(file.toFile()))) {
                Object closure = loadis.invoke(null, in, display, null);
                if (closure != null) {
                    try {
                        Field protoField = closure.getClass().getField("prototype");
                        Object proto = protoField.get(closure);
                        if (proto != null) {
                            int upvalues = proto.getClass().getField("numUpvalues").getInt(proto);
                            int maxStack = proto.getClass().getField("maxStacksize").getInt(proto);
                            if (upvalues >= UPVALUE_WARN_LIMIT || maxStack >= LOCAL_WARN_LIMIT) {
                                warned++;
                                String msg = String.format(
                                    "near Kahlua2 limit (maxStack=%d, upvalues=%d)", maxStack, upvalues
                                );
                                if (jsonMode) {
                                    if (warningsJson.length() > 0) warningsJson.append(",");
                                    warningsJson.append("{\"file\":\"").append(jsonEscape(display))
                                        .append("\",\"message\":\"").append(jsonEscape(msg)).append("\"}");
                                } else {
                                    System.out.println("WARN " + display + ": " + msg);
                                }
                            }
                        }
                    } catch (Throwable ignored) {
                        // Prototype field layout may shift across PZ updates; syntax check already passed.
                    }
                }
            } catch (Throwable raw) {
                Throwable t = (raw instanceof InvocationTargetException && raw.getCause() != null)
                    ? raw.getCause()
                    : raw;
                failed++;
                String msg = t.getMessage();
                if (msg == null || msg.isEmpty()) msg = t.getClass().getSimpleName();
                msg = msg.replace('\n', ' ').replace('\r', ' ').trim();
                if (jsonMode) {
                    if (errorsJson.length() > 0) errorsJson.append(",");
                    errorsJson.append("{\"file\":\"").append(jsonEscape(display))
                        .append("\",\"type\":\"").append(jsonEscape(t.getClass().getSimpleName()))
                        .append("\",\"message\":\"").append(jsonEscape(msg)).append("\"}");
                } else {
                    System.out.println("FAIL " + display + ": " + t.getClass().getSimpleName() + ": " + msg);
                }
            }
        }

        if (jsonMode) {
            System.out.println(
                "{\"scanned\":" + scanned
                    + ",\"failed\":" + failed
                    + ",\"warned\":" + warned
                    + ",\"errors\":[" + errorsJson + "]"
                    + ",\"warnings\":[" + warningsJson + "]}"
            );
        } else {
            System.out.println("KahluaSyntaxCheck: scanned=" + scanned + " failed=" + failed + " warned=" + warned);
        }
        System.exit(failed == 0 ? 0 : 1);
    }
}
