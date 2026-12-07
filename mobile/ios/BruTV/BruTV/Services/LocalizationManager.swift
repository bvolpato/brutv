import Foundation
import SwiftUI

public enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case system = "system"
    case english = "en"
    case portuguese = "pt-BR"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system:
            return LocalizationManager.shared.isPortuguese ? "Automático (Padrão do Sistema)" : "System Default"
        case .english:
            return "English"
        case .portuguese:
            return "Português (Brasil)"
        }
    }
}

public final class LocalizationManager: ObservableObject {
    public static let shared = LocalizationManager()

    private let languageKey = "brutv.settings.language"

    @Published public var selectedLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(selectedLanguage.rawValue, forKey: languageKey)
            updateEffectiveLanguage()
        }
    }

    @Published public private(set) var isPortuguese: Bool = false

    private init() {
        if let saved = UserDefaults.standard.string(forKey: languageKey),
           let lang = AppLanguage(rawValue: saved) {
            self.selectedLanguage = lang
        } else {
            self.selectedLanguage = .system
        }
        updateEffectiveLanguage()
    }

    private func updateEffectiveLanguage() {
        switch selectedLanguage {
        case .english:
            isPortuguese = false
        case .portuguese:
            isPortuguese = true
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? ""
            let code = Locale.current.language.languageCode?.identifier.lowercased() ?? ""
            isPortuguese = preferred.hasPrefix("pt") || code.hasPrefix("pt")
        }
    }

    public func t(_ key: String) -> String {
        guard isPortuguese else {
            return translationsEN[key] ?? key
        }
        return translationsPT[key] ?? translationsEN[key] ?? key
    }

    // Comprehensive Portuguese (Brazil) translations dictionary
    private let translationsPT: [String: String] = [
        "PLAYBACK HEALTH": "DIAGNÓSTICO DE REPRODUÇÃO",
        "Playback diagnostics": "Diagnóstico de reprodução",
        "BruTV playback diagnostics": "Diagnóstico de reprodução do BruTV",
        "Share playback summary": "Compartilhar resumo de reprodução",
        "Clear playback summaries": "Limpar resumos de reprodução",
        "No playback summaries yet.": "Nenhum resumo de reprodução ainda.",
        "Active time": "Tempo ativo",
        "Startup": "Início",
        "Buffering events": "Interrupções por buffer",
        "Buffering time": "Tempo em buffer",
        "Longest buffer": "Maior espera por buffer",
        "Recovery retries": "Tentativas de recuperação",
        "Current session": "Sessão atual",
        "Stopped": "Encerrada",
        "Ended": "Concluída",
        "Failed": "Falhou",
        "Switched": "Conteúdo alterado",
        "Interrupted": "Interrompida",
        "Video": "Vídeo",
        "Playback health stays on this device. Reports exclude channels, provider URLs, account details, and device identifiers.": "Os diagnósticos ficam neste aparelho. Os relatórios não incluem canais, URLs de provedores, dados da conta ou identificadores do dispositivo.",
        "These summaries measure player-reported buffering, not frozen video frames or general app hangs.": "Estes resumos medem a espera por buffer informada pelo player, não quadros de vídeo congelados nem travamentos gerais do aplicativo.",
        "Up to 10 recent summaries and one current-session checkpoint are saved when playback activity changes. History resets after an app version, build, or OS major update. Clearing resets saved and current data; new playback activity starts a fresh summary.": "São salvos até 10 resumos recentes e um resumo parcial da sessão atual quando a atividade de reprodução muda. O histórico é limpo após uma atualização da versão ou compilação do aplicativo ou da versão principal do sistema. Limpar remove os dados salvos e atuais; uma nova atividade de reprodução inicia outro resumo.",
        "Active time includes playing and waiting, excluding pauses. Startup ends when the player reports playing, not at the first decoded frame. Apple crash and app-hang reports depend on your analytics sharing settings.": "O tempo ativo inclui reprodução e espera, sem as pausas. O período de inicialização termina quando o player informa que está reproduzindo, não no primeiro quadro decodificado. Os relatórios de falhas e travamentos da Apple dependem dos seus ajustes de compartilhamento de análise.",
        "Counters stop at the last saved playback event; the interruption's cause is unknown.": "Os contadores vão até o último evento de reprodução salvo; a causa da interrupção é desconhecida.",
        // MARK: - Navigation & General
        "BruTV": "BruTV",
        "Home": "Início",
        "Live TV": "TV ao Vivo",
        "Movies": "Filmes",
        "Series": "Séries",
        "Favorites": "Favoritos",
        "Settings": "Configurações",
        "Search": "Buscar",
        "Connected": "Conectado",
        "Viewer": "Espectador",
        "Cancel": "Cancelar",
        "Confirm": "Confirmar",
        "Back": "Voltar",
        "Back to Channels": "Voltar aos Canais",
        "Retry": "Tentar novamente",
        "Close": "Fechar",
        "Loading": "Carregando...",
        "OK": "OK",
        "Clear": "Limpar",
        "Done": "Concluído",
        "Copied": "Copiado",
        "Copy Link": "Copiar Link",
        "Share QR": "Compartilhar QR",
        "Choose Photo": "Escolher Foto",
        "Open Settings": "Abrir Ajustes",
        "Minimize": "Minimizar",
        "Stop": "Parar",

        // MARK: - App Splash & Sign In
        "IPTV that just works.": "IPTV simples e direto ao ponto.",
        "Signing in to BruTV...": "Conectando ao BruTV...",
        "Could not sign in": "Não foi possível conectar",
        "This BruTV link is not valid.": "Este link do BruTV não é válido.",

        // MARK: - Login Screen
        "Login type": "Tipo de acesso",
        "Xtream Codes": "Xtream Codes",
        "M3U Playlist": "Lista M3U",
        "Connect Server": "Conectar ao Servidor",
        "Load Playlist": "Carregar Lista",
        "Connecting...": "Conectando...",
        "Scan QR Code": "Escanear QR Code",
        "Scan a BruTV sign-in QR code with the camera or from a photo.": "Escaneie o QR Code de acesso do BruTV com a câmera ou foto.",
        "Paste a BruTV sign-in link or playlist URL.": "Cole um link de acesso ou URL de lista de reprodução.",
        "Got a BruTV QR code? Tap Scan QR Code. Got a link? Copy it, then tap Paste.": "Tem um QR Code do BruTV? Toque em Escanear. Tem um link? Copie e toque em Colar.",
        "Fill Test Credentials": "Preencher Dados de Teste",
        "SAVED PROFILES": "PERFIS SALVOS",
        "SERVER ADDRESS": "ENDEREÇO DO SERVIDOR",
        "USERNAME": "USUÁRIO",
        "PASSWORD": "SENHA",
        "PLAYLIST URL": "URL DA LISTA",
        "Username": "Usuário",
        "Password": "Senha",
        "Hide password": "Ocultar senha",
        "Show password": "Exibir senha",
        "Hides your password.": "Oculta sua senha.",
        "Shows your password.": "Exibe sua senha.",
        "Paste an .m3u or .m3u8 link. Xtream get.php links unlock movies and series too.": "Cole um link .m3u ou .m3u8. Links Xtream get.php também liberam filmes e séries.",
        "The clipboard does not contain a BruTV link or playlist URL.": "A área de transferência não contém um link do BruTV ou URL de lista.",

        // MARK: - Login QR Scanner & Sharing
        "Sign-In QR Code": "QR Code de Acesso",
        "Sign-in QR code": "QR Code de acesso",
        "Scan with the Camera app on iPhone or iPad. BruTV opens and signs in.": "Escaneie com a Câmera do iPhone ou iPad. O BruTV abrirá e conectará automaticamente.",
        "BruTV sign-in for %@": "Acesso ao BruTV para %@",
        "Share Link": "Compartilhar Link",
        "Join BruTV": "Entrar no BruTV",
        "Link opens BruTV directly or prompts to download the app if not installed.": "O link abre o BruTV diretamente ou oferece download se não instalado.",
        "This code contains the password. Share it only with people you trust. Anyone with it can use this subscription.": "Este código contém a senha. Compartilhe apenas com pessoas de confiança. Qualquer pessoa com ele pode usar esta assinatura.",
        "Point the camera at a BruTV sign-in QR code.": "Aponte a câmera para o QR Code de acesso do BruTV.",
        "Camera access is off for BruTV.": "O acesso à câmera está desativado para o BruTV.",
        "No camera is available. Choose a photo of the QR code instead.": "Nenhuma câmera disponível. Escolha uma foto do QR Code.",
        "That photo could not be opened.": "Não foi possível abrir esta foto.",
        "No BruTV QR code was found in that photo.": "Nenhum QR Code do BruTV foi encontrado nesta foto.",
        "This QR code is not a BruTV sign-in code.": "Este QR Code não é um código de acesso do BruTV.",

        // MARK: - Home View
        "BruTV Home": "Início BruTV",
        "Welcome back, %@": "Bem-vindo de volta, %@",
        "Discover live channels, top movies and series": "Descubra canais ao vivo, filmes e séries",
        "FEATURED MOVIE": "FILME EM DESTAQUE",
        "Play Movie": "Assistir Filme",
        "Watch Series": "Assistir Série",
        "Recently Watched": "Assistidos Recentemente",
        "Favorite Channels": "Canais Favoritos",
        "Top Rated Movies": "Filmes Mais Votados",
        "Top Rated Series": "Séries Mais Votadas",
        "High Ratings": "Mais Votados",
        "Popular": "Populares",
        "No channels watched yet": "Nenhum canal assistido ainda",
        "No recently watched channels": "Nenhum canal assistido recentemente",
        "Tune into any Live TV channel to see your recent history here.": "Assista a qualquer canal de TV ao vivo para ver seu histórico aqui.",
        "No favorites added yet": "Nenhum favorito adicionado ainda",
        "Tap the heart icon on any channel to pin it right to your home screen.": "Toque no ícone de coração em qualquer canal para fixá-lo aqui.",
        "Tap the heart icon on any channel to pin it here.": "Toque no ícone de coração em qualquer canal para fixá-lo aqui.",
        "Refresh home recommendations": "Atualizar recomendações do início",
        "See All": "Ver Todos",
        "Browse Live TV": "Explorar TV ao Vivo",
        "More Info": "Mais Informações",
        "Filter favorites or recents...": "Filtrar favoritos ou recentes...",

        // MARK: - Live TV View
        "All Channels": "Todos os Canais",
        "ALL CHANNELS": "TODOS OS CANAIS",
        "Select a Category": "Escolha uma Categoria",
        "Search categories...": "Buscar categorias...",
        "Back to Categories": "Voltar às Categorias",
        "Search channels...": "Buscar canais...",
        "Clear search": "Limpar busca",
        "Removes the channel search text.": "Remove o texto de busca de canais.",
        "Categories": "Categorias",
        "CATEGORIES": "CATEGORIAS",
        "Hide Categories": "Ocultar Categorias",
        "Show Categories": "Exibir Categorias",
        "No channels found": "Nenhum canal encontrado",
        "channels": "canais",
        "Loading channels...": "Carregando canais...",
        "Try adjusting your search query or category filter.": "Tente ajustar sua busca ou filtro de categoria.",
        "Reset Filters": "Limpar Filtros",
        "Playing now": "Reproduzindo",

        // MARK: - VOD & Series
        "Default": "Padrão",
        "Top Rated": "Mais Votados",
        "A–Z": "A–Z",
        "All Movies": "Todos os Filmes",
        "ALL MOVIES": "TODOS OS FILMES",
        "Search movies...": "Buscar filmes...",
        "Removes the movie search text.": "Remove o texto de busca de filmes.",
        "No movies found": "Nenhum filme encontrado",
        "movies": "filmes",
        "Loading movies...": "Carregando filmes...",
        "All Series": "Todas as Séries",
        "ALL SERIES": "TODAS AS SÉRIES",
        "Search series...": "Buscar séries...",
        "Removes the series search text.": "Remove o texto de busca de séries.",
        "No series found": "Nenhuma série encontrada",
        "series": "séries",
        "Loading series...": "Carregando séries...",
        "Overview": "Sinopse",
        "Cast": "Elenco",
        "Director": "Direção",
        "Director: %@": "Direção: %@",
        "Genre": "Gênero",
        "Seasons": "Temporadas",
        "Season": "Temporada",
        "Season %@": "Temporada %@",
        "Episodes": "Episódios",
        "Episode": "Episódio",
        "Loading seasons & episodes...": "Carregando temporadas e episódios...",
        "Failed to load episodes: %@": "Falha ao carregar episódios: %@",
        "No episodes available": "Nenhum episódio disponível",
        "%d episodes": "%d episódios",
        "1 episode": "1 episódio",
        "%d min": "%d min",

        // MARK: - Player & Overlays
        "Connecting to stream...": "Conectando ao canal...",
        "Buffering broadcast...": "Carregando transmissão...",
        "Buffering...": "Carregando...",
        "Playback Error": "Erro de Reprodução",
        "Open in VLC": "Abrir no VLC",
        "Channel Guide": "Guia de Canais",
        "Close Guide": "Fechar Guia",
        "Close Player": "Fechar Reprodutor",
        "LIVE": "AO VIVO",
        "DELAYED": "ATRASADO",
        "SERIES": "SÉRIE",
        "MOVIE": "FILME",
        "Rewind 10 seconds": "Voltar 10 segundos",
        "Forward 10 seconds": "Avançar 10 segundos",
        "Fast forward 10 seconds": "Avançar 10 segundos",
        "Pause": "Pausar",
        "Play": "Reproduzir",
        "Mute": "Mudo",
        "Unmute": "Ativar som",
        "Mute audio": "Silenciar áudio",
        "Unmute audio": "Ativar som do áudio",
        "Previous Channel": "Canal Anterior",
        "Next Channel": "Próximo Canal",
        "Previous channel": "Canal anterior",
        "Next channel": "Próximo canal",
        "Previous Episode": "Episódio Anterior",
        "Next Episode": "Próximo Episódio",
        "Audio & Subtitles": "Áudio e Legendas",
        "Audio and Subtitles": "Áudio e Legendas",
        "Audio language": "Idioma do Áudio",
        "Audio Track": "Faixa de Áudio",
        "Default Audio": "Áudio Padrão",
        "Subtitles": "Legendas",
        "Off": "Desativado",
        "Live rewind position": "Posição de retorno ao vivo",
        "Playback progress scrubber": "Barra de progresso de reprodução",
        "Stop playback": "Parar reprodução",
        "Pause playback": "Pausar reprodução",
        "Resume playback": "Retomar reprodução",
        "Stop playback and return": "Parar reprodução e voltar",
        "Stop playback and return to channels": "Parar reprodução e voltar aos canais",
        "Keep playing in the mini player": "Continuar assistindo no mini reprodutor",
        "Close player and stop playback": "Fechar reprodutor e parar reprodução",
        "Opens the full screen player": "Abre o reprodutor em tela cheia",
        "Browse channels": "Navegar pelos canais",
        "Select audio language and subtitles": "Selecionar idioma do áudio e legendas",
        "Show or hide stream telemetry": "Exibir ou ocultar estatísticas técnicas",
        "More Options": "Mais Opções",
        "Change Aspect Ratio": "Alterar Proporção da Tela",
        "Aspect": "Proporção",
        "Aspect: %@": "Proporção: %@",
        "Aspect ratio": "Proporção da tela",
        "Aspect ratio: %@": "Proporção da tela: %@",
        "Fit Screen": "Ajustar à Tela",
        "Fill Screen": "Preencher Tela",
        "16 : 9 Widescreen": "16 : 9 Widescreen",
        "4 : 3 Classic": "4 : 3 Clássico",
        "Stream Telemetry HUD": "Estatísticas Técnicas (HUD)",
        "Hide Stream Stats": "Ocultar Estatísticas",
        "Show Stream Stats": "Exibir Estatísticas",
        "Picture in Picture": "Picture in Picture",
        "Exit Picture in Picture": "Sair do Picture in Picture",
        "Enter Full Screen": "Tela Cheia",
        "Exit Full Screen": "Sair da Tela Cheia",
        "Full Screen": "Tela Cheia",
        "GO LIVE": "AO VIVO",
        "Buffer": "Buffer",
        "Buffer %@": "Buffer %@",
        "Live • %@ buffered": "Ao Vivo • %@ em buffer",
        "Live": "Ao Vivo",
        "buffered": "em buffer",
        "Series Playing": "Reproduzindo Série",
        "Movie Playing": "Reproduzindo Filme",
        "Paused": "Pausado",

        // MARK: - Channel Card
        "Live Broadcast": "Transmissão ao Vivo",
        "Play %@": "Assistir a %@",
        "Channel %d, %@": "Canal %d, %@",
        "Remove %@ from Favorites": "Remover %@ dos Favoritos",
        "Add %@ to Favorites": "Adicionar %@ aos Favoritos",
        "Remove favorite": "Remover favorito",
        "Add favorite": "Adicionar aos favoritos",

        // MARK: - Tech Stats HUD
        "STREAM TELEMETRY": "ESTATÍSTICAS DA TRANSMISSÃO",
        "Buffer Ahead": "Buffer à Frente",
        "Resolution": "Resolução",
        "Bitrate": "Taxa de Bits",
        "Dropped Frames": "Quadros Perdidos",
        "Stalls Count": "Travamentos",
        "Analyzing...": "Analisando...",
        "Local Stream": "Transmissão Local",
        "Auto / Detecting": "Automático / Detectando",

        // MARK: - Settings View
        "LANGUAGE": "IDIOMA",
        "LANGUAGE & REGION": "IDIOMA E REGIÃO",
        "Choose the language for BruTV interface and menus.": "Escolha o idioma para os menus e interface do BruTV.",
        "Language": "Idioma",
        "ACCOUNT & SUBSCRIPTION": "CONTA E ASSINATURA",
        "Status": "Status",
        "Expires": "Expira em",
        "Max Connections": "Conexões Máximas",
        "Source": "Origem",
        "Server Address": "Endereço do Servidor",
        "Playlist": "Lista de Reprodução",
        "Share Sign-In QR Code": "Compartilhar QR Code de Acesso",
        "PLAYBACK & BUFFERING ENGINE": "REPRODUÇÃO E MOTOR DE BUFFER",
        "Buffer Profile": "Perfil de Buffer",
        "Stream Protocol": "Protocolo de Transmissão",
        "Hardware Acceleration": "Aceleração por Hardware",
        "LIVE REWIND": "VOLTAR AO VIVO (TIMESHIFT)",
        "Pause & Rewind Live TV": "Pausar e Voltar TV ao Vivo",
        "CACHE & DATA": "CACHE E DADOS",
        "CACHE & STORAGE": "CACHE E ARMAZENAMENTO",
        "Clear Logo & Poster Cache": "Limpar Cache de Logos e Capas",
        "Clear Image Cache": "Limpar Cache de Imagens",
        "Clear Image & Catalog Cache": "Limpar Cache de Imagens e Catálogo",
        "Refresh Channel Listings": "Atualizar Lista de Canais",
        "Image cache cleared": "Cache de imagens limpo",
        "Channel listings refreshed": "Lista de canais atualizada",
        "Search guide...": "Buscar no guia...",
        "Log Out & Switch Server": "Sair e Trocar de Servidor",
        "Log Out": "Sair da Conta",
        "Settings & Engine": "Configurações e Reprodução",
        "SIGN OUT": "DESCONECTAR",
        "Sign Out of BruTV": "Sair do BruTV",
        "Are you sure you want to sign out?": "Tem certeza que deseja sair da conta?",
        "Are you sure you want to log out of this IPTV server?": "Tem certeza de que deseja sair deste servidor IPTV?",
        "Are you sure you want to clear the local image and catalog cache?": "Tem certeza que deseja limpar o cache local de imagens e catálogo?",
        "This will clear temporarily cached channel logos and movie covers.": "Isso limpará logos de canais e capas de filmes armazenados temporariamente.",

        // Buffer Profiles & Formats
        "Ultra Low Latency (1.5s)": "Latência Ultra Baixa (1.5s)",
        "Balanced / Default (4.0s)": "Equilibrado / Padrão (4.0s)",
        "High Stability / Cellular (10.0s)": "Alta Estabilidade / Dados Móveis (10.0s)",
        "Apple HLS (.m3u8)": "Apple HLS (.m3u8)",
        "MPEG-TS (.ts, most compatible)": "MPEG-TS (.ts, mais compatível)",
        "Buffer profiles request more or less video ahead of playback. The actual delay and stability depend on the stream, connection, and device.": "Os perfis ajustam a quantidade de vídeo em buffer à frente da reprodução. O atraso e a estabilidade dependem da transmissão, da conexão e do dispositivo.",
        "Compatible live channels keep a temporary local buffer for pause and rewind. Playback starts when the first recorded segment is available; startup time depends on the provider. The buffer keeps up to 10 minutes within 256 MiB and is deleted when playback closes or changes channels. Unsupported streams use ordinary playback.": "Canais ao vivo compatíveis mantêm um buffer local temporário para pausar e voltar. A reprodução começa quando o primeiro segmento gravado está disponível; o tempo de início depende do provedor. O buffer mantém até 10 minutos dentro de 256 MiB e é excluído ao fechar ou trocar de canal. Transmissões incompatíveis usam a reprodução normal.",

        // Playback Errors & Messages
        "Invalid stream URL.": "URL de transmissão inválida.",
        "Invalid movie URL.": "URL de filme inválida.",
        "Invalid episode URL.": "URL de episódio inválida.",
        "Stream unavailable or connection lost.": "Transmissão indisponível ou conexão perdida.",
        "Failed to load media.": "Falha ao carregar mídia.",
        "The server returned an invalid response.": "O servidor retornou uma resposta inválida.",
        "Network connection timed out.": "Tempo limite de conexão esgotado.",
        "The stream could not be loaded.": "Não foi possível carregar a transmissão.",
        "Buffering rewind…": "Preparando retrocesso…",

        // New UX & Profile Features
        "Continue Watching": "Continuar Assistindo",
        "left": "restantes",
        "NOW": "AGORA",
        "Next": "A seguir",
        "Default Aspect Ratio": "Proporção Padrão",
        "Auto-Play Next Episode": "Reproduzir Próximo Episódio",
        "SWITCH PROFILE": "TROCAR DE PERFIL",
        "Could not switch profile": "Não foi possível trocar de perfil",
        "Rename": "Renomear",
        "Delete": "Excluir",
        "Rename Profile": "Renomear Perfil",
        "Delete Profile": "Excluir Perfil",
        "Profile name": "Nome do perfil",
        "Save": "Salvar",
        "Manage profile": "Gerenciar perfil",
        "Are you sure you want to remove this saved profile?": "Tem certeza de que deseja remover este perfil salvo?",
        "Compatible live channels keep a temporary local buffer for pause and rewind. Playback starts when the initial buffer is ready; startup time depends on the provider. The buffer keeps up to 30 minutes within 2 GiB and is deleted when playback closes or changes channels. Unsupported streams use ordinary playback.": "Canais ao vivo compatíveis mantêm um buffer local temporário para pausar e voltar. A reprodução começa quando o buffer inicial está pronto; o tempo de início depende do provedor. O buffer mantém até 30 minutos dentro de 2 GiB e é excluído ao fechar ou trocar de canal. Transmissões incompatíveis usam a reprodução normal.",
        "Compatible live channels keep a temporary local buffer for pause and rewind. Playback starts when the initial buffer is ready; startup time depends on the provider. The buffer keeps up to 20 minutes within 512 MiB and is deleted when playback closes or changes channels. Unsupported streams use ordinary playback.": "Canais ao vivo compatíveis mantêm um buffer local temporário para pausar e voltar. A reprodução começa quando o buffer inicial está pronto; o tempo de início depende do provedor. O buffer mantém até 20 minutos dentro de 512 MiB e é excluído ao fechar ou trocar de canal. Transmissões incompatíveis usam a reprodução normal.",
        "Compatible live channels keep a temporary local buffer for pause and rewind. Playback starts when the initial buffer is ready; startup time depends on the provider. The buffer keeps up to 10 minutes within 96 MiB and is deleted when playback closes or changes channels. Unsupported streams use ordinary playback.": "Canais ao vivo compatíveis mantêm um buffer local temporário para pausar e voltar. A reprodução começa quando o buffer inicial está pronto; o tempo de início depende do provedor. O buffer mantém até 10 minutos dentro de 96 MiB e é excluído ao fechar ou trocar de canal. Transmissões incompatíveis usam a reprodução normal."
    ]

    private let translationsEN: [String: String] = [:]
}

extension String {
    public var localized: String {
        LocalizationManager.shared.t(self)
    }
}
