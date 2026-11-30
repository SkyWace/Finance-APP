package com.financeapp.banksync.backup;

import com.financeapp.core.backup.RemoteBackupConfig;
import com.financeapp.core.port.RemoteBackupStore;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;
import tools.jackson.databind.node.ArrayNode;
import tools.jackson.databind.node.ObjectNode;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HexFormat;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Faux serveur GitHub (API REST et API Git, telles que documentees) : depot vide initialise,
 * commit unique ajout + suppression, branche jamais forcee, jeton uniquement dans l'en-tete.
 */
class GitHubBackupStoreTest {

    private static final String TOKEN = "github_pat_TEST0123456789abcdef";
    private final JsonMapper json = JsonMapper.builder().build();
    private HttpServer server;

    /** Etat du depot simule. */
    private boolean privateRepo = true;
    private boolean push = true;
    private String head; // null = depot vide
    private final Map<String, byte[]> blobs = new HashMap<>();
    private final Map<String, Map<String, String>> trees = new HashMap<>(); // sha arbre -> chemin -> sha blob
    private final Map<String, String> commitTree = new HashMap<>();
    private final List<String> requests = new ArrayList<>();
    private boolean forcedRef;
    private int commits;

    private static String sha(byte[] data) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-1").digest(data));
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private RemoteBackupStore store() throws IOException {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/", this::handle);
        server.start();
        return new GitHubBackupStore(URI.create("http://127.0.0.1:" + server.getAddress().getPort()),
                HttpClient.newHttpClient());
    }

    @AfterEach
    void stop() {
        if (server != null) {
            server.stop(0);
        }
    }

    private void handle(HttpExchange ex) throws IOException {
        String method = ex.getRequestMethod();
        String path = ex.getRequestURI().getPath();
        String query = ex.getRequestURI().getRawQuery();
        requests.add(method + " " + path + (query == null ? "" : "?" + query));
        if (!("Bearer " + TOKEN).equals(ex.getRequestHeaders().getFirst("Authorization"))) {
            reply(ex, 401, json.createObjectNode().put("message", "Bad credentials"));
            return;
        }
        byte[] body = ex.getRequestBody().readAllBytes();
        String base = "/repos/moi/sauvegardes";
        if (!path.startsWith(base)) {
            reply(ex, 404, json.createObjectNode().put("message", "Not Found"));
            return;
        }
        String rest = path.substring(base.length());
        JsonNode in = body.length == 0 ? null : json.readTree(body);
        switch (method + " " + rest.replaceAll("[0-9a-f]{40}", "{sha}")) {
            case "GET " -> {
                ObjectNode repo = json.createObjectNode().put("private", privateRepo).put("default_branch", "main");
                repo.putObject("permissions").put("push", push);
                reply(ex, 200, repo);
            }
            case "GET /git/ref/heads/main" -> {
                if (head == null) {
                    reply(ex, 409, json.createObjectNode().put("message", "Git Repository is empty."));
                } else {
                    ObjectNode r = json.createObjectNode();
                    r.putObject("object").put("sha", head);
                    reply(ex, 200, r);
                }
            }
            case "PUT /contents/sauvegarde/LISEZMOI.md" -> {
                assertNull(head, "initialisation seulement d'un depot vide");
                byte[] content = Base64.getDecoder().decode(in.path("content").asString());
                String blob = sha(content);
                blobs.put(blob, content);
                Map<String, String> tree = new LinkedHashMap<>(Map.of("sauvegarde/LISEZMOI.md", blob));
                String treeSha = sha(tree.toString().getBytes(StandardCharsets.UTF_8));
                trees.put(treeSha, tree);
                head = sha(("init" + treeSha).getBytes(StandardCharsets.UTF_8));
                commitTree.put(head, treeSha);
                reply(ex, 201, json.createObjectNode());
            }
            case "GET /git/commits/{sha}" -> {
                ObjectNode c = json.createObjectNode();
                c.putObject("tree").put("sha", commitTree.get(rest.substring(rest.lastIndexOf('/') + 1)));
                reply(ex, 200, c);
            }
            case "POST /git/blobs" -> {
                assertEquals("base64", in.path("encoding").asString());
                byte[] content = Base64.getDecoder().decode(in.path("content").asString());
                blobs.put(sha(content), content);
                reply(ex, 201, json.createObjectNode().put("sha", sha(content)));
            }
            case "POST /git/trees" -> {
                Map<String, String> tree = new LinkedHashMap<>(trees.get(in.path("base_tree").asString()));
                for (JsonNode e : in.path("tree")) {
                    if (e.path("sha").isNull()) {
                        assertNotNull(tree.remove(e.path("path").asString()), "suppression d'un fichier existant");
                    } else {
                        tree.put(e.path("path").asString(), e.path("sha").asString());
                    }
                }
                String treeSha = sha(tree.toString().getBytes(StandardCharsets.UTF_8));
                trees.put(treeSha, tree);
                reply(ex, 201, json.createObjectNode().put("sha", treeSha));
            }
            case "POST /git/commits" -> {
                assertEquals(head, in.path("parents").get(0).asString(), "commit pose sur la tete de la branche");
                String c = sha((in.path("tree").asString() + commits).getBytes(StandardCharsets.UTF_8));
                commitTree.put(c, in.path("tree").asString());
                commits++;
                reply(ex, 201, json.createObjectNode().put("sha", c));
            }
            case "PATCH /git/refs/heads/main" -> {
                forcedRef |= in.path("force").asBoolean(true);
                head = in.path("sha").asString();
                reply(ex, 200, json.createObjectNode());
            }
            case "GET /contents/sauvegarde" -> {
                Map<String, String> tree = head == null ? Map.of() : trees.get(commitTree.get(head));
                ArrayNode list = json.createArrayNode();
                tree.forEach((p, b) -> {
                    if (p.startsWith("sauvegarde/")) {
                        list.addObject().put("type", "file").put("name", p.substring("sauvegarde/".length()))
                                .put("sha", b).put("size", blobs.get(b).length);
                    }
                });
                if (list.isEmpty()) {
                    reply(ex, 404, json.createObjectNode().put("message", "Not Found"));
                } else {
                    reply(ex, 200, list);
                }
            }
            case "GET /git/blobs/{sha}" -> {
                byte[] content = blobs.get(rest.substring(rest.lastIndexOf('/') + 1));
                // GitHub coupe le base64 en lignes de 60 caracteres
                String b64 = Base64.getMimeEncoder(60, "\n".getBytes(StandardCharsets.UTF_8)).encodeToString(content);
                reply(ex, 200, json.createObjectNode().put("encoding", "base64").put("content", b64));
            }
            default -> reply(ex, 404, json.createObjectNode().put("message", "Not Found"));
        }
    }

    private void reply(HttpExchange ex, int status, JsonNode body) throws IOException {
        byte[] bytes = json.writeValueAsBytes(body);
        ex.getResponseHeaders().add("Content-Type", "application/json");
        ex.sendResponseHeaders(status, bytes.length);
        ex.getResponseBody().write(bytes);
        ex.close();
    }

    private static RemoteBackupConfig config(String token) {
        return RemoteBackupConfig.of("https://github.com/moi/sauvegardes", "sauvegarde", token);
    }

    @Test
    void writesReadsAndRotatesInSingleCommits() throws Exception {
        RemoteBackupStore store = store();
        RemoteBackupConfig config = config(TOKEN);
        assertEquals(new RemoteBackupStore.Access(true, true), store.check(config));
        assertTrue(store.list(config).isEmpty(), "depot vide");

        byte[] big = new byte[3 * 1024 * 1024];
        new java.util.Random(7).nextBytes(big);
        store.commit(config, Map.of("a.db", big, "a.db.key", "cle".getBytes(StandardCharsets.UTF_8)), List.of(), "Sauvegarde");
        store.commit(config, Map.of("b.db", "deux".getBytes(StandardCharsets.UTF_8)), List.of("a.db", "a.db.key"), "Rotation");

        List<RemoteBackupStore.RemoteFile> files = store.list(config);
        assertEquals(Set.of("LISEZMOI.md", "b.db"), files.stream().map(RemoteBackupStore.RemoteFile::name)
                .collect(java.util.stream.Collectors.toSet()));
        RemoteBackupStore.RemoteFile b = files.stream().filter(f -> f.name().equals("b.db")).findFirst().orElseThrow();
        assertArrayEquals("deux".getBytes(StandardCharsets.UTF_8), store.download(config, b));
        assertEquals(2, commits, "un commit par envoi (ajout et suppression ensemble)");
        assertFalse(forcedRef, "historique jamais reecrit");
        assertTrue(requests.stream().noneMatch(r -> r.contains(TOKEN)), "jeton jamais dans une adresse");

        // Gros fichier : relu a l'identique
        store.commit(config, Map.of("c.db", big), List.of(), "Gros");
        RemoteBackupStore.RemoteFile c = store.list(config).stream().filter(f -> f.name().equals("c.db")).findFirst()
                .orElseThrow();
        assertArrayEquals(big, store.download(config, c));
    }

    @Test
    void explainsErrorsWithoutLeakingTheToken() throws Exception {
        RemoteBackupStore store = store();
        IOException refused = assertThrows(IOException.class, () -> store.check(config("github_pat_FAUX")));
        assertTrue(refused.getMessage().contains("jeton d'accès refusé"), refused.getMessage());
        assertFalse(refused.getMessage().contains("FAUX"));

        IOException missing = assertThrows(IOException.class,
                () -> store.check(RemoteBackupConfig.of("moi/inconnu", "", TOKEN)));
        assertTrue(missing.getMessage().contains("dépôt introuvable"), missing.getMessage());

        privateRepo = false;
        push = false;
        assertEquals(new RemoteBackupStore.Access(false, false), store.check(config(TOKEN)));
        assertThrows(IllegalArgumentException.class,
                () -> store.commit(config(TOKEN), Map.of("../evil.db", new byte[1]), List.of(), "x"));
        assertTrue(config(TOKEN).toString().contains("masqué"));
        assertFalse(config(TOKEN).toString().contains(TOKEN));
    }
}
