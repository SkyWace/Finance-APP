package com.financeapp.core.port;

import com.financeapp.core.backup.RemoteBackupConfig;

import java.io.IOException;
import java.util.Collection;
import java.util.List;
import java.util.Map;

/** Depot distant des sauvegardes chiffrees (GitHub) : seul acces reseau de cette fonction. */
public interface RemoteBackupStore {

    /** Etat du depot vu avec le jeton fourni. */
    record Access(boolean privateRepository, boolean canWrite) {
    }

    /** Fichier present dans le dossier des sauvegardes. */
    record RemoteFile(String name, String sha, long size) {
    }

    /** Verifie le depot et les droits du jeton (aucune ecriture). */
    Access check(RemoteBackupConfig config) throws IOException;

    /** Fichiers du dossier des sauvegardes (vide si le dossier n'existe pas encore). */
    List<RemoteFile> list(RemoteBackupConfig config) throws IOException;

    byte[] download(RemoteBackupConfig config, RemoteFile file) throws IOException;

    /**
     * Ajoute et supprime des fichiers du dossier en un seul commit (rien n'est modifie en
     * cas d'echec).
     *
     * @param add    nom du fichier → contenu
     * @param delete noms des fichiers a supprimer
     */
    void commit(RemoteBackupConfig config, Map<String, byte[]> add, Collection<String> delete, String message)
            throws IOException;
}
