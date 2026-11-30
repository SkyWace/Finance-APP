package com.financeapp.banksync.backup;

import com.financeapp.core.backup.RemoteBackupConfig;
import com.financeapp.core.port.RemoteBackupStore;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;
import tools.jackson.databind.node.ArrayNode;
import tools.jackson.databind.node.ObjectNode;

import java.io.IOException;
import java.net.ProxySelector;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.HttpTimeoutException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Collection;
import java.util.List;
import java.util.Map;

/**
 * Sauvegardes dans un depot GitHub de l'utilisateur, par l'API REST (jeton d'acces de
 * l'utilisateur, en-tete Authorization uniquement ; jamais dans une adresse ni un journal).
 *
 * <p>Ecriture en un seul commit par l'API Git (blobs, arbre, commit, deplacement de la
 * branche) : ajout de la nouvelle sauvegarde et suppression des plus anciennes ensemble,
 * fichiers jusqu'a 100 Mo. Un depot vide est initialise par un premier fichier.
 */
public final class GitHubBackupStore implements RemoteBackupStore {

    /** Limite de l'API GitHub pour un fichier (blob). */
    static final long MAX_FILE_SIZE = 95L * 1024 * 1024;
    private static final Duration CONNECT_TIMEOUT = Duration.ofSeconds(15);
    private static final Duration TIMEOUT = Duration.ofMinutes(3);

    private final URI api;
    private final HttpClient http;
    private final JsonMapper json = JsonMapper.builder().build();

    public GitHubBackupStore() {
        this(URI.create("https://api.github.com"), HttpClient.newBuilder()
                .version(HttpClient.Version.HTTP_1_1)
                .proxy(ProxySelector.getDefault())
                .connectTimeout(CONNECT_TIMEOUT)
                .followRedirects(HttpClient.Redirect.NORMAL)
                .build());
    }

    /** Pour les tests : serveur local. */
    public GitHubBackupStore(URI api, HttpClient http) {
        this.api = api;
        this.http = http;
    }

    // ------------------------------------------------------------------ lecture

    @Override
    public Access check(RemoteBackupConfig config) throws IOException {
        JsonNode repo = call(config, "GET", repoPath(config), null, "Dépôt");
        return new Access(repo.path("private").asBoolean(false), repo.path("permissions").path("push").asBoolean(false));
    }

    @Override
    public List<RemoteFile> list(RemoteBackupConfig config) throws IOException {
        HttpResponse<byte[]> response = send(config, "GET", repoPath(config) + "/contents/" + path(config.folder()), null);
        List<RemoteFile> files = new ArrayList<>();
        if (response.statusCode() == 404) {
            return files; // dossier (ou depot) encore vide
        }
        JsonNode body = parse(response, "Liste des sauvegardes");
        if (!body.isArray()) {
            throw new IOException("« " + config.folder() + " » n'est pas un dossier du dépôt");
        }
        for (JsonNode f : body) {
            if ("file".equals(f.path("type").asString(""))) {
                files.add(new RemoteFile(f.path("name").asString(""), f.path("sha").asString(""), f.path("size").asLong(0)));
            }
        }
        return files;
    }

    @Override
    public byte[] download(RemoteBackupConfig config, RemoteFile file) throws IOException {
        if (!file.sha().matches("[0-9a-f]{40,64}")) {
            throw new IOException("Fichier distant invalide");
        }
        JsonNode blob = call(config, "GET", repoPath(config) + "/git/blobs/" + file.sha(), null, "Téléchargement");
        if (!"base64".equals(blob.path("encoding").asString(""))) {
            throw new IOException("Format de fichier inattendu");
        }
        return Base64.getMimeDecoder().decode(blob.path("content").asString(""));
    }

    // ------------------------------------------------------------------ ecriture

    @Override
    public void commit(RemoteBackupConfig config, Map<String, byte[]> add, Collection<String> delete, String message)
            throws IOException {
        for (Map.Entry<String, byte[]> e : add.entrySet()) {
            checkName(e.getKey());
            if (e.getValue().length > MAX_FILE_SIZE) {
                throw new IOException("Sauvegarde trop volumineuse pour GitHub (" + (e.getValue().length / (1024 * 1024))
                        + " Mo, 95 Mo au plus) : réduisez la taille des justificatifs joints.");
            }
        }
        delete.forEach(GitHubBackupStore::checkName);
        JsonNode repo = call(config, "GET", repoPath(config), null, "Dépôt");
        String branch = repo.path("default_branch").asString("main");
        String head = headCommit(config, branch);
        if (head == null) {
            initialize(config, branch);
            head = headCommit(config, branch);
            if (head == null) {
                throw new IOException("Impossible d'initialiser le dépôt vide");
            }
        }
        String baseTree = call(config, "GET", repoPath(config) + "/git/commits/" + head, null, "Dépôt")
                .path("tree").path("sha").asString("");

        ArrayNode entries = json.createArrayNode();
        for (Map.Entry<String, byte[]> e : add.entrySet()) {
            ObjectNode blob = json.createObjectNode();
            blob.put("content", Base64.getEncoder().encodeToString(e.getValue()));
            blob.put("encoding", "base64");
            String sha = call(config, "POST", repoPath(config) + "/git/blobs", blob, "Envoi").path("sha").asString("");
            entries.add(entry(config.folder() + "/" + e.getKey(), sha));
        }
        for (String name : delete) {
            entries.add(entry(config.folder() + "/" + name, null));
        }
        ObjectNode tree = json.createObjectNode();
        tree.put("base_tree", baseTree);
        tree.set("tree", entries);
        String treeSha = call(config, "POST", repoPath(config) + "/git/trees", tree, "Envoi").path("sha").asString("");

        ObjectNode commit = json.createObjectNode();
        commit.put("message", message);
        commit.put("tree", treeSha);
        commit.putArray("parents").add(head);
        String commitSha = call(config, "POST", repoPath(config) + "/git/commits", commit, "Envoi").path("sha").asString("");

        ObjectNode ref = json.createObjectNode();
        ref.put("sha", commitSha);
        ref.put("force", false); // jamais de reecriture de l'historique
        call(config, "PATCH", repoPath(config) + "/git/refs/heads/" + path(branch), ref, "Envoi");
    }

    private ObjectNode entry(String path, String sha) {
        ObjectNode e = json.createObjectNode();
        e.put("path", path);
        e.put("mode", "100644");
        e.put("type", "blob");
        if (sha == null) {
            e.putNull("sha"); // suppression
        } else {
            e.put("sha", sha);
        }
        return e;
    }

    /** Dernier commit de la branche, ou null si le depot est vide. */
    private String headCommit(RemoteBackupConfig config, String branch) throws IOException {
        HttpResponse<byte[]> r = send(config, "GET", repoPath(config) + "/git/ref/heads/" + path(branch), null);
        if (r.statusCode() == 404 || r.statusCode() == 409) {
            return null; // depot vide
        }
        return parse(r, "Dépôt").path("object").path("sha").asString(null);
    }

    /** Premier fichier d'un depot vide (l'API Git ne fonctionne pas sans commit initial). */
    private void initialize(RemoteBackupConfig config, String branch) throws IOException {
        // Sans branche precisee, GitHub cree la branche par defaut du depot (branch).
        ObjectNode body = json.createObjectNode();
        body.put("message", "Dossier des sauvegardes FinanceApp");
        body.put("content", Base64.getEncoder().encodeToString(("Sauvegardes chiffrées de FinanceApp. "
                + "Elles ne s'ouvrent qu'avec le mot de passe maître de l'application.\n").getBytes(StandardCharsets.UTF_8)));
        call(config, "PUT", repoPath(config) + "/contents/" + path(config.folder() + "/LISEZMOI.md"), body, "Initialisation");
    }

    // ------------------------------------------------------------------ HTTP

    private JsonNode call(RemoteBackupConfig config, String method, String path, JsonNode body, String what)
            throws IOException {
        return parse(send(config, method, path, body), what);
    }

    private HttpResponse<byte[]> send(RemoteBackupConfig config, String method, String path, JsonNode body)
            throws IOException {
        HttpRequest.Builder request = HttpRequest.newBuilder(api.resolve(path))
                .timeout(TIMEOUT)
                .header("Accept", "application/vnd.github+json")
                .header("X-GitHub-Api-Version", "2022-11-28")
                .header("User-Agent", "FinanceApp-backup")
                .header("Authorization", "Bearer " + config.token());
        if (body == null) {
            request.method(method, HttpRequest.BodyPublishers.noBody());
        } else {
            request.header("Content-Type", "application/json")
                    .method(method, HttpRequest.BodyPublishers.ofByteArray(json.writeValueAsBytes(body)));
        }
        try {
            return http.send(request.build(), HttpResponse.BodyHandlers.ofByteArray());
        } catch (HttpTimeoutException e) {
            throw new IOException("GitHub n'a pas répondu à temps", e);
        } catch (java.net.ConnectException | java.nio.channels.UnresolvedAddressException e) {
            throw new IOException("Impossible de joindre GitHub (connexion à Internet ?)", e);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new IOException("Opération interrompue", e);
        }
    }

    private JsonNode parse(HttpResponse<byte[]> response, String what) throws IOException {
        int code = response.statusCode();
        if (code >= 200 && code < 300) {
            return json.readTree(response.body());
        }
        // Le corps de la reponse n'est jamais journalise ni affiche tel quel.
        throw new IOException(what + " : " + switch (code) {
            case 401 -> "jeton d'accès refusé (expiré ou révoqué ?)";
            case 403 -> "accès refusé : le jeton doit avoir le droit « Contents : Read and write » sur ce dépôt";
            case 404 -> "dépôt introuvable, ou le jeton n'y a pas accès";
            case 409 -> "conflit avec le contenu du dépôt, réessayez";
            case 422 -> "modification refusée par GitHub (le dépôt a changé entre-temps ?), réessayez";
            default -> "GitHub a répondu " + code;
        });
    }

    private static String repoPath(RemoteBackupConfig config) {
        return "/repos/" + path(config.owner()) + "/" + path(config.repo());
    }

    /** Encode chaque segment d'un chemin (les "/" sont conserves). */
    private static String path(String value) {
        StringBuilder out = new StringBuilder();
        for (String part : value.split("/", -1)) {
            if (!out.isEmpty()) {
                out.append('/');
            }
            out.append(URLEncoder.encode(part, StandardCharsets.UTF_8).replace("+", "%20"));
        }
        return out.toString();
    }

    private static void checkName(String name) {
        if (!name.matches("[A-Za-z0-9_.-]{1,200}") || name.startsWith(".")) {
            throw new IllegalArgumentException("Nom de fichier invalide : " + name);
        }
    }
}
