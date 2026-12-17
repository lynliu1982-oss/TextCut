import Foundation

enum SpeechLanguage {
    static func resolve(manual: String, preferred: [String], supported: Set<Locale>) -> Locale? {
        guard let raw = manual.isEmpty ? preferred.first : manual else { return nil }
        let tag = Locale(identifier: raw)
        guard let code = tag.language.languageCode?.identifier else { return nil }
        let region = tag.region?.identifier
        let script = tag.language.script?.identifier
        let options = supported.sorted { $0.identifier < $1.identifier }
        if code == "zh" || code == "yue" || code == "cmn" {
            let cantonese = code == "yue" || (code == "zh" && script != "Hans" && ["HK","MO"].contains(region ?? ""))
            let target = cantonese ? "HK" : (script == "Hant" ? "TW" : "CN")
            return options.first {
                let language = $0.language.languageCode?.identifier
                return (language == "zh" || language == (cantonese ? "yue" : "cmn")) && $0.region?.identifier == target
            }
        }
        let matches = options.filter { $0.language.languageCode?.identifier == code }
        if let exact = matches.first(where: { $0.region?.identifier == region }) { return exact }
        if code == "en", let us = matches.first(where: { $0.region?.identifier == "US" }) { return us }
        return matches.first(where: { $0.language.script?.identifier == script }) ?? matches.first
    }
}

enum AppLanguage: String, CaseIterable {
    case system = "", english = "en", mandarin = "zh", taiwan = "zh-TW", japanese = "ja"
    case german = "de", french = "fr", spanish = "es", portuguese = "pt", korean = "ko"

    static func active(_ choice: String, preferred: [String]) -> AppLanguage {
        if choice == "zh-HK" { return .taiwan }
        if let manual = AppLanguage(rawValue: choice), manual != .system { return manual }
        let locale = Locale(identifier:preferred.first ?? "en-US")
        switch locale.language.languageCode?.identifier {
        case "zh", "cmn": return locale.language.script?.identifier == "Hant" ? .taiwan : .mandarin
        case "yue": return .taiwan
        case let code?: return AppLanguage(rawValue:code) ?? .english
        default: return .english
        }
    }

    // Only the UI falls back to English. Keep the original speech region and script.
    static func speechID(_ choice: String, preferred: [String]) -> String {
        if choice.isEmpty { return preferred.first ?? "en-US" }
        return active(choice,preferred:preferred).identifier(preferred:preferred)
    }

    func identifier(preferred: [String]) -> String {
        switch self {
        case .mandarin: return "zh-Hans-CN"
        case .taiwan:
            if let tag = preferred.first {
                let locale = Locale(identifier:tag)
                if locale.language.languageCode?.identifier == "yue" || ["HK","MO"].contains(locale.region?.identifier ?? "") { return "zh-Hant-HK" }
            }
            return "zh-Hant-TW"
        case .system: return Self.active("",preferred:preferred).identifier(preferred:preferred)
        default:
            if let tag = preferred.first(where:{ Locale(identifier:$0).language.languageCode?.identifier == rawValue }) { return tag }
            return ["en":"en-US","ja":"ja-JP","de":"de-DE","fr":"fr-FR","es":"es-ES","pt":"pt-BR","ko":"ko-KR"][rawValue] ?? "en-US"
        }
    }
}

enum UIString: CaseIterable {
    case pickWords, permissions, video, empty, unsupported, importMovie, record, language, system, retranscribe, editCaption, restore, onlyCaption, cancel, save, speed, pause, restoreFirst, remove, selectPauses, deselectAll, search, delete, back, title, instructions, replace, name, gallery, download, processing, noExports, done, notice, ok, settings, rename, invalidName, taken, photos, both, savedPhotos, photosDenied
    func text(_ language: AppLanguage) -> String {
        let index: Int
        switch language {
        case .english, .system: index = 0
        case .mandarin: index = 1
        case .taiwan: index = 2
        case .japanese: index = 3
        case .german: index = 4
        case .french: index = 5
        case .spanish: index = 6
        case .portuguese: index = 7
        case .korean: index = 8
        }
        return translations[index]
    }
    private var translations: [String] {
        switch self {
        case .permissions: return ["Allow the required camera and microphone permissions in Settings.","请在系统设置中允许所需的相机和麦克风权限。","請在系統設定中允許使用相機和麥克風。","設定でカメラとマイクの使用を許可してください。","Erlaube Kamera und Mikrofon in den Einstellungen.","Autorisez la caméra et le micro dans Réglages.","Permite el acceso a la cámara y al micrófono en Ajustes.","Permita o acesso à câmera e ao microfone nos Ajustes.","설정에서 카메라와 마이크 접근을 허용하세요."]
        case .video: return ["Choose a video with audio.","请使用含声音的视频。","請選擇有聲音的影片。","音声のある動画を選んでください。","Wähle ein Video mit Ton.","Choisissez une vidéo avec du son.","Elige un vídeo con sonido.","Escolha um vídeo com áudio.","소리가 있는 동영상을 선택하세요."]
        case .empty: return ["No speech found.","未识别到语音。","未辨識到語音。","音声が見つかりませんでした。","Keine Sprache erkannt.","Aucune parole détectée.","No se detectó voz.","Nenhuma fala detectada.","음성이 감지되지 않았습니다."]
        case .unsupported: return ["On-device transcription unavailable. Check device support or select another language.","此设备或语言暂不支持本地转写，请在地球菜单中选择支持的语言。","此裝置或語言暫不支援本機轉錄，請在地球選單中選擇支援的語言。","この端末または言語では文字起こしが利用できません。地球のメニューで対応言語を選んでください。","Lokale Transkription nicht verfügbar. Prüfe dein Gerät oder wähle eine andere Sprache.","Transcription locale indisponible. Vérifiez votre appareil ou choisissez une autre langue.","Transcripción local no disponible. Comprueba tu dispositivo o elige otro idioma.","Transcrição local indisponível. Verifique o dispositivo ou escolha outro idioma.","기기에서 음성을 인식할 수 없습니다. 기기 지원 여부를 확인하거나 다른 언어를 선택하세요."]
        case .importMovie: return ["Import","导入视频","匯入影片","動画を読み込む","Importieren","Importer","Importar","Importar","가져오기"]
        case .record: return ["Record","拍摄","拍攝","撮影","Aufnehmen","Filmer","Grabar","Gravar","촬영"]
        case .language: return ["Language","语言","語言","言語","Sprache","Langue","Idioma","Idioma","언어"]
        case .system: return ["Follow System","跟随系统","跟隨系統","システムに合わせる","Systemsprache","Langue du système","Idioma del sistema","Idioma do sistema","시스템 언어"]
        case .retranscribe: return ["Transcribe again and reset cuts","重新识别并重置剪辑","重新辨識並重設剪輯","文字起こしをやり直して編集をリセット","Neu transkribieren und Schnitte zurücksetzen","Retranscrire et réinitialiser les coupes","Volver a transcribir y restablecer los cortes","Transcrever novamente e redefinir cortes","다시 인식하고 편집 초기화"]
        case .editCaption: return ["Edit caption","修改字幕","修改字幕","字幕を編集","Untertitel bearbeiten","Modifier le sous-titre","Editar subtítulo","Editar legenda","자막 수정"]
        case .restore: return ["Restore transcript","恢复识别原文","還原辨識原文","認識結果に戻す","Originaltext wiederherstellen","Rétablir la transcription","Restaurar transcripción","Restaurar transcrição","원문 복원"]
        case .onlyCaption: return ["Caption only, no cuts","仅改字幕，不剪视频","只改字幕，不剪影片","字幕のみ変更","Nur Untertitel, kein Schnitt","Sous-titres seuls, sans coupe","Solo subtítulos, sin cortes","Só legendas, sem cortes","자막만 수정하고 영상은 유지"]
        case .cancel: return ["Cancel","取消","取消","キャンセル","Abbrechen","Annuler","Cancelar","Cancelar","취소"]
        case .save: return ["Save","保存","儲存","保存","Sichern","Enregistrer","Guardar","Salvar","저장"]
        case .speed: return ["Speed","倍速","倍速","再生速度","Tempo","Vitesse","Velocidad","Velocidade","속도"]
        case .pause: return ["Pause ","停顿 ","停頓 ","無音 ","Pause ","Pause ","Pausa ","Pausa ","무음 "]
        case .restoreFirst: return ["Restore transcript before word cuts","先恢复原文再按词剪辑","先還原原文再剪詞","単語編集には原文を復元","Vor dem Schneiden einzelner Wörter Originaltext wiederherstellen","Rétablir le texte avant de couper un mot","Restaura el texto antes de cortar palabras","Restaure o texto antes de cortar palavras","단어를 자르려면 원문을 먼저 복원하세요"]
        case .remove: return ["Remove ","删除 ","刪除 ","削除 ","Entfernen: ","Supprimer : ","Eliminar: ","Remover: ","삭제: "]
        case .pickWords: return ["Select words to remove","选择要删除的词","選擇要刪除的詞","削除する単語を選択","Wörter zum Löschen auswählen","Sélectionner les mots à retirer","Elige palabras para eliminar","Selecione as palavras a remover","삭제할 단어 선택"]
        case .selectPauses: return ["Select All Pauses","全选停顿","全選停頓","すべての無音を選択","Alle Pausen auswählen","Sélectionner toutes les pauses","Seleccionar todas las pausas","Selecionar todas as pausas","모든 무음 선택"]
        case .deselectAll: return ["Deselect All","全部取消选择","取消全部選取","選択をすべて解除","Alle abwählen","Tout désélectionner","Deseleccionar todo","Desmarcar tudo","모두 선택 해제"]
        case .search: return ["Search","搜索","搜尋","検索","Suchen","Rechercher","Buscar","Buscar","검색"]
        case .delete: return ["Delete","确认删除","確認刪除","削除を確定","Löschen","Supprimer","Eliminar","Excluir","삭제"]
        case .back: return ["Back","返回","返回","戻る","Zurück","Retour","Volver","Voltar","뒤로"]
        case .title: return ["Edit video by deleting words","像删文字一样剪视频","像刪文字一樣剪影片","文字を消すように動画を編集","Video durch Löschen von Wörtern schneiden","Montez en supprimant des mots","Edita el vídeo borrando palabras","Edite o vídeo apagando palavras","단어를 지워 동영상 편집"]
        case .instructions: return ["Import or record, then tap sentences to cut them.","导入或拍摄，再点选不想保留的句子。","匯入或拍攝，再點選不想保留的句子。","動画を読み込むか撮影して、不要な文をタップします。","Importiere oder filme ein Video und tippe auf die Sätze, die du entfernen möchtest.","Importez ou filmez une vidéo, puis touchez les phrases à couper.","Importa o graba un vídeo y toca las frases que quieras cortar.","Importe ou grave um vídeo e toque nas frases que deseja cortar.","동영상을 가져오거나 촬영한 뒤 삭제할 문장을 탭하세요."]
        case .replace: return ["New videos replace the current edit. Originals stay intact.","新视频将替换当前剪辑，原片不变。","新影片會取代目前的剪輯，原始影片不變。","新しい動画を開くと編集中の内容が置き換わります。元の動画は変わりません。","Ein neues Video ersetzt die aktuelle Bearbeitung. Das Original bleibt erhalten.","Une nouvelle vidéo remplace le montage actuel. L’original reste intact.","El nuevo vídeo sustituirá la edición actual. El original se conserva.","O novo vídeo substitui a edição atual. O original é preservado.","새 동영상이 현재 편집을 대체합니다. 원본은 그대로 유지됩니다."]
        case .name: return ["TextCut","文字快剪","文字快剪","TextCut","TextCut","TextCut","TextCut","TextCut","TextCut"]
        case .gallery: return ["My Videos","作品","作品","作品","Videos","Vidéos","Vídeos","Vídeos","내 동영상"]
        case .download: return ["Downloading speech model…","正在下载语音模型…","正在下載語音模型…","音声モデルをダウンロード中…","Sprachmodell wird geladen…","Téléchargement du modèle vocal…","Descargando modelo de voz…","Baixando modelo de voz…","음성 모델 다운로드 중…"]
        case .processing: return ["Processing…","处理中…","處理中…","処理中…","Verarbeitung…","Traitement…","Procesando…","Processando…","처리 중…"]
        case .noExports: return ["No exports yet","还没有作品","還沒有作品","作品はまだありません","Noch keine Exporte","Aucun export","Aún no hay exportaciones","Nenhuma exportação","내보낸 동영상이 없습니다"]
        case .done: return ["Done","完成","完成","完了","Fertig","Terminé","Listo","Concluir","완료"]
        case .notice: return ["Notice","提示","提示","お知らせ","Hinweis","Information","Aviso","Aviso","알림"]
        case .ok: return ["OK","好","好","OK","OK","OK","Aceptar","OK","확인"]
        case .rename: return ["Rename","重命名","重新命名","名前を変更","Umbenennen","Renommer","Cambiar nombre","Renomear","이름 변경"]
        case .invalidName: return ["Invalid name","文件名无效","檔名無效","無効な名前","Ungültiger Name","Nom invalide","Nombre no válido","Nome inválido","잘못된 이름"]
        case .taken: return ["Name in use","文件名已存在","檔名已存在","同名のファイルがあります","Name vergeben","Nom déjà utilisé","Nombre en uso","Nome em uso","이미 사용 중인 이름"]
        case .photos: return ["Save to Photos","保存到相册","儲存至相簿","写真に保存","In Fotos sichern","Enregistrer dans Photos","Guardar en Fotos","Salvar em Fotos","사진에 저장"]
        case .both: return ["My Videos and Photos","作品和相册","作品和相簿","作品と写真","Meine Videos und Fotos","Mes vidéos et Photos","Mis vídeos y Fotos","Meus vídeos e Fotos","내 동영상 및 사진"]
        case .savedPhotos: return ["Saved to Photos","已保存到相册","已儲存至相簿","写真に保存しました","In Fotos gesichert","Enregistré dans Photos","Guardado en Fotos","Salvo em Fotos","사진에 저장됨"]
        case .photosDenied: return ["Allow adding to Photos in Settings.","作品已保留，请在设置中允许添加到相册。","作品已保留，請在設定中允許加入相簿。","設定で写真への追加を許可してください。","Zugriff auf Fotos erlauben.","Autorisez l’ajout à Photos.","Permite añadir a Fotos.","Permita adicionar a Fotos.","사진 추가를 허용하세요."]
        case .settings: return ["Settings","设置","設定","設定","Einstellungen","Réglages","Ajustes","Ajustes","설정"]
        }
    }
}
