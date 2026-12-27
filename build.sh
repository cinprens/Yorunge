#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
DEST="${1:-$PWD/build}"
APP="$DEST/Yörünge.app"
BIN="$APP/Contents/MacOS"
CACHE="$(/usr/bin/getconf DARWIN_USER_TEMP_DIR)Yorunge-ModuleCache"
mkdir -p "$BIN" "$APP/Contents/Resources" "$CACHE"
install -m 644 LICENSE "$APP/Contents/Resources/LICENSE"
cp Info.plist "$APP/Contents/"
install -m 644 Scripts/chat_archive_{check,reader}.py "$APP/Contents/Resources/"
cp Art/Yorunge.icns Art/Musmula.png "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/Yetenek"
cp Yetenek/{HazirBeceriler.json,LICENSES.txt} "$APP/Contents/Resources/Yetenek/"
mkdir -p "$APP/Contents/Resources/Araclar"
install -m 644 "Projeler/Metin Ölçer/index.html" "$APP/Contents/Resources/Araclar/MetinOlcer.html"
swift -module-cache-path "$CACHE" Araclar/Paketle.swift "$APP/Contents/Resources/Araclar"
install -m 755 Sources/evren-yerel.py "$APP/Contents/Resources/evren-yerel.py"
install -m 644 Sources/cli_{bridge,codex,claude}.py "$APP/Contents/Resources/"
install -m 644 Sources/evren_{compat,probe,release,update,agent,compaction,specialists,reviews,mcp,events,paths}.py "$APP/Contents/Resources/"
flags=(-target arm64-apple-macosx14.0 -swift-version 5 -module-cache-path "$CACHE")
swiftc "${flags[@]}" -O -parse-as-library Sources/FactoryEngine.swift -o "$BIN/yorunge-factory"
swiftc "${flags[@]}" -O Sources/{LocalHTTP,ProjectTools,ProjectSnapshot,ApprovalPolicy,FileActions,SafeTerminal,TerminalAction,UnslothStream,Worker}.swift -o "$BIN/yorunge-local"
swiftc "${flags[@]}" -O Sources/{LocalHTTP,ModelOptions,Unsloth,UnslothSetup,UnslothMain}.swift -o "$BIN/yorunge-unsloth"
swiftc "${flags[@]}" -O Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session,ToolCalculator,FactoryToolView,KitchenPanel,ToolPanel,SemanticPanel,Appearance,ProjectViews,HistoryPanel,AttachmentViews,GenerationViews,AtlasViews,TeamViews,SkillPanel,PerformancePanel,Desktop,Orbit,Activity,VisualSpec,VisualConversions,PlotDiagram,FlowDiagram,VisualCard,VisualGallery,MessageText,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,TimePanel,ProjectBrain,EvidenceCheck,BrainSession,BrainPanel,WorkspaceTask,WorkspaceViews,PreviewTest,PreviewFiles,PreviewPython,PreviewWeb,PreviewSession,PreviewPanel,Preferences,Connections,UpdatePanel,PersonalVault,ArchiveDatabase,ArchiveReader,PersonalArchive,PersonalPanel,PersonalBootstrap,App}.swift -o "$BIN/Yorunge"
codesign --force --sign - "$BIN/yorunge-factory"
codesign --force --sign - "$BIN/yorunge-local"
codesign --force --sign - "$BIN/yorunge-unsloth"
codesign --force --sign - "$APP"
codesign --verify --strict --deep "$APP"
if [[ "${YORUNGE_ARCHIVE:-0}" != 0 ]]; then
    /usr/bin/python3 -I -B archive_build.py "$APP" >&2
fi
echo "$APP"
