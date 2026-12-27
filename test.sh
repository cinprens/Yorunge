#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
CACHE="$(/usr/bin/getconf DARWIN_USER_TEMP_DIR)Yorunge-ModuleCache"
mkdir -p build "$CACHE"
/usr/bin/python3 -I -B Tests/BuildArchiveTests.py
/usr/bin/python3 -I -B Tests/ChatArchiveCheckTests.py
flags=(-target arm64-apple-macosx14.0 -swift-version 5 -module-cache-path "$CACHE")
swiftc "${flags[@]}" Sources/ArchiveDatabase.swift Tests/ArchiveDatabaseTests.swift -o build/ArchiveDatabaseTests
build/ArchiveDatabaseTests
swiftc "${flags[@]}" -D ARCHIVE_TESTS Sources/{PersonalVault,ArchiveDatabase,ArchiveReader,PersonalArchive}.swift Tests/PersonalArchiveTests.swift -o build/PersonalArchiveTests
build/PersonalArchiveTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage}.swift Tests/ChatImageTests.swift -o build/ChatImageTests
build/ChatImageTests
swiftc "${flags[@]}" Sources/ProjectTools.swift Tests/ToolsTests.swift -o build/ToolsTests
swiftc "${flags[@]}" -O Sources/{LocalHTTP,ProjectTools,ApprovalPolicy,FileActions}.swift Tests/FileActionsTests.swift -o build/FileActionsTests
swiftc "${flags[@]}" -O Sources/{LocalHTTP,ProjectTools,SafeTerminal,TerminalAction}.swift Tests/TerminalTests.swift -o build/TerminalTests
build/ToolsTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,ApprovalPolicy}.swift Tests/ApprovalPolicyTests.swift -o build/ApprovalPolicyTests
build/ApprovalPolicyTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,ProjectSnapshot}.swift Tests/ProjectSnapshotTests.swift -o build/ProjectSnapshotTests
build/ProjectSnapshotTests
/usr/bin/python3 -I -B Tests/EvrenEvents.py
/usr/bin/python3 -I -B Tests/EvrenPaths.py
/usr/bin/python3 -I -B Tests/ClaudeCLITests.py
/usr/bin/python3 -I -B Tests/CodexCLITests.py
/usr/bin/python3 -I -B Tests/ExternalCLIBridgeTests.py
build/FileActionsTests
build/TerminalTests
worker="build/Yörünge.app/Contents/MacOS/yorunge-local"
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,PreviewFiles}.swift Tests/PreviewFilesTests.swift -o build/PreviewFilesTests
build/PreviewFilesTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,PreviewFiles,PreviewSession}.swift Tests/PreviewSessionTests.swift -o build/PreviewSessionTests
build/PreviewSessionTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,PreviewFiles,PreviewTest,PreviewWeb}.swift Tests/PreviewWebTests.swift -o build/PreviewWebTests
build/PreviewWebTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,PreviewFiles,PreviewTest,PreviewWeb}.swift Tests/PreviewTestTests.swift -o build/PreviewTestTests
build/PreviewTestTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,ApprovalPolicy,FileActions,UndoStore}.swift Tests/UndoStoreTests.swift -o build/UndoStoreTests
build/UndoStoreTests
swiftc "${flags[@]}" Sources/{LocalHTTP,SpecialistRouting,ModelOptions,Performance,PerformanceStore,ProjectTools,ProjectSnapshot,ApprovalPolicy,FileActions,UndoStore,TimeVault}.swift Tests/TimeVaultTests.swift -o build/TimeVaultTests
build/TimeVaultTests
swiftc "${flags[@]}" Sources/{LocalHTTP,SpecialistRouting,ModelOptions,Performance,PerformanceStore,ProjectTools,ProjectSnapshot,MemoryPrivacy,ProjectBrain}.swift Tests/ProjectBrainTests.swift -o build/ProjectBrainTests
build/ProjectBrainTests
swiftc "${flags[@]}" Sources/{ProjectTools,EvidenceCheck}.swift Tests/EvidenceCheckTests.swift -o build/EvidenceCheckTests
build/EvidenceCheckTests
mkdir -p build/PreviewPythonTests
cp "$worker" build/PreviewPythonTests/yorunge-local
swiftc "${flags[@]}" Sources/PreviewPython.swift Tests/PreviewPythonTests.swift -o build/PreviewPythonTests/PreviewPythonTests
build/PreviewPythonTests/PreviewPythonTests
python3 -B Tests/Integration.py "$worker"
python3 -B Tests/AgentIntegration.py "$worker"
python3 -B Tests/ApprovalWorkerTests.py "$worker"
python3 -B Tests/LocalEvren.py "build/Yörünge.app/Contents/Resources/evren-yerel.py"
/usr/bin/python3 -I -B Tests/EvrenCompactionTests.py
/usr/bin/python3 -I -B Tests/EvrenSpecialistTests.py
for test in PerformanceTests PerformanceStoreTests SkillStorageTests; do
    swiftc "${flags[@]}" Sources/{LocalHTTP,SpecialistRouting,ModelOptions,Performance,PerformanceStore,SkillStorage}.swift "Tests/$test.swift" -o "build/$test"
    "build/$test"
done
swiftc "${flags[@]}" Sources/SpecialistRouting.swift Tests/SpecialistRoutingTests.swift -o build/SpecialistRoutingTests
build/SpecialistRoutingTests
/usr/bin/python3 -I -B Tests/EvrenRelease.py
/usr/bin/python3 -I -B Tests/EvrenUpdate.py
current=$(/usr/bin/python3 -I -B Sources/evren_update.py status | /usr/bin/python3 -I -c 'import sys,json;print(json.load(sys.stdin).get("current",""))')
if [ -n "$current" ]; then
    /usr/bin/python3 -I -B Tests/EvrenProbe.py "$current"
fi
mkdir -p build/SessionTest
cp Tests/Fixtures/SessionFixture.py build/SessionTest/evren-yerel.py
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift Tests/LocalSession.swift -o build/SessionTest/LocalSession
build/SessionTest/LocalSession
mkdir -p build/AgentSession
install -m 755 Tests/Fixtures/UnslothAgentWorker.py build/AgentSession/yorunge-local
cp Tests/Fixtures/UnslothAgentWorker.py build/AgentSession/evren-yerel.py
cp Tests/Fixtures/UnslothAgentWorker.py build/AgentSession/evren_agent.py
cp Tests/Fixtures/UnslothAgentWorker.py build/AgentSession/cli_bridge.py
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift Tests/UnslothAgentSession.swift -o build/AgentSession/UnslothAgentSession
build/AgentSession/UnslothAgentSession
mkdir -p build/WorkspaceSession
cp Tests/Fixtures/WorkspaceWorker.py build/WorkspaceSession/evren_agent.py
cp "$worker" build/WorkspaceSession/yorunge-local
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,PreviewWeb,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift Tests/WorkspaceTaskTests.swift -o build/WorkspaceSession/WorkspaceTaskTests
build/WorkspaceSession/WorkspaceTaskTests
mkdir -p build/ApprovalSession
cp Tests/Fixtures/ApprovalWorker.py build/ApprovalSession/evren_agent.py
cp Tests/Fixtures/ApprovalWorker.py build/ApprovalSession/cli_bridge.py
cp "$worker" build/ApprovalSession/yorunge-local
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift -D APPROVAL_TESTS Tests/ApprovalSessionTests.swift -o build/ApprovalSession/ApprovalSessionTests
build/ApprovalSession/ApprovalSessionTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift -D APPROVAL_TESTS Tests/ModelOptionsTests.swift -o build/ModelOptionsTests
build/ModelOptionsTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift -D APPROVAL_TESTS Tests/VisualReviewerTests.swift -o build/VisualReviewerTests
build/VisualReviewerTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift -D APPROVAL_TESTS Tests/PlaySessionTests.swift -o build/PlaySessionTests
build/PlaySessionTests
mkdir -p build/UnslothTest/{MacOS,Resources}
cp "$PWD/build/Yörünge.app/Contents/Resources/"{evren-yerel,evren_compat,evren_probe,evren_mcp}.py build/UnslothTest/Resources/
swiftc "${flags[@]}" Sources/{LocalHTTP,ModelOptions,Unsloth}.swift Tests/UnslothProbe.swift -o build/UnslothTest/MacOS/yorunge-unsloth
if [ -n "$current" ]; then
    /usr/bin/python3 -I -B Tests/EvrenAgentIntegration.py "$worker"
fi
python3 -B Tests/UnslothIntegration.py
python3 -B Tests/UnslothAgentIntegration.py "$worker"
mkdir -p build/SkillSession
cp Tests/Fixtures/SkillWorker.py build/SkillSession/evren_agent.py
cp Tests/Fixtures/SkillWorker.py build/SkillSession/cli_bridge.py
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift -D SKILL_TESTS Tests/SkillSessionTests.swift -o build/SkillSession/SkillSessionTests
build/SkillSession/SkillSessionTests
for test in LiveAtlasTests BrainSessionTests SkillReviewerTests SkillBookTests PerformanceCaptureTests SpecialistSessionTests ContextMemoryTests TaskMemoryTests LongContextTests ProjectTests HistorySearchTests LibraryTests MemorySession SemanticIndexTests ScopedIndexTests RecallTests ConsentTests ConnectionTests UpdateScheduleTests; do
    swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift "Tests/$test.swift" -o "build/$test"
    "build/$test"
done
swiftc "${flags[@]}" Sources/{Appearance,VisualRequest,VisualSpec,VisualConversions,PlotDiagram,FlowDiagram,VisualCard,MessageText}.swift Tests/MessageTextTests.swift -o build/MessageTextTests
build/MessageTextTests

swiftc "${flags[@]}" Sources/{LocalHTTP,EmbeddingClient}.swift Tests/EmbeddingClientTests.swift -o build/EmbeddingClientTests
build/EmbeddingClientTests
for test in VectorCache SemanticText MemoryPrivacy; do
    swiftc "${flags[@]}" "Sources/$test.swift" "Tests/${test}Tests.swift" -o "build/${test}Tests"
    "build/${test}Tests"
done

mkdir -p build/RecallTest
cp Tests/Fixtures/RecallFixture.py build/RecallTest/evren-yerel.py
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift Tests/AutoRecallTests.swift -o build/RecallTest/AutoRecallTests
build/RecallTest/AutoRecallTests

for test in VisualConversionsTests VisualSpecTests; do
    swiftc "${flags[@]}" Sources/{VisualRequest,VisualSpec,VisualConversions}.swift "Tests/$test.swift" -o "build/$test"
    "build/$test"
done

swiftc "${flags[@]}" Sources/{ProjectTools,MemoryPrivacy,AtlasTrail}.swift Tests/AtlasTrailTests.swift -o build/AtlasTrailTests
build/AtlasTrailTests

swiftc "${flags[@]}" Sources/LocalCalculation.swift Tests/LocalCalculationTests.swift -o build/LocalCalculationTests
build/LocalCalculationTests
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,PreviewFiles,ToolFactory,LocalTools}.swift Tests/LocalToolsTests.swift -o build/LocalToolsTests
build/LocalToolsTests
mkdir -p build/LocalToolSession
cp Tests/Fixtures/ToolWorker.py build/LocalToolSession/evren_agent.py
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift Tests/ToolSessionTests.swift -o build/LocalToolSession/ToolSessionTests
swift -module-cache-path "$CACHE" Araclar/Paketle.swift build/TestPack
build/LocalToolSession/ToolSessionTests build/TestPack/Katalog.json
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,PreviewFiles,PreviewTest,PreviewWeb,ToolFactory,LocalTools}.swift Tests/ToolPackTests.swift -o build/ToolPackTests
build/ToolPackTests build/TestPack/Katalog.json

# Isolated tool agent, recipe engine and kitchen. All model fixtures are synthetic.
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,PreviewFiles,ToolFactory,LocalTools,ToolPhrases}.swift Tests/ToolPhrasesTests.swift -o build/ToolPhrasesTests
build/ToolPhrasesTests build/TestPack/Katalog.json
swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,PreviewFiles,ToolFactory,LocalTools,MemoryPrivacy,EmbeddingClient,ToolSemantics}.swift Tests/ToolSemanticsTests.swift -o build/ToolSemanticsTests
build/ToolSemanticsTests build/TestPack/Katalog.json
mkdir -p build/KitchenSession
cp "$worker" build/KitchenSession/yorunge-local
cp "$(dirname "$worker")/yorunge-factory" build/KitchenSession/yorunge-factory
/usr/bin/python3 -I -B Tests/FactoryEngineTests.py build/KitchenSession/yorunge-factory
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift Tests/ToolKitchenTests.swift -o build/KitchenSession/ToolKitchenTests
/usr/bin/python3 -I -B Tests/ToolKitchenIntegration.py build/KitchenSession/ToolKitchenTests

swiftc "${flags[@]}" Sources/{LocalHTTP,ProjectTools,PreviewFiles,ToolFactory,LocalTools,ToolIdentity}.swift Tests/ToolIdentityTests.swift -o build/ToolIdentityTests
build/ToolIdentityTests
mkdir -p build/ToolQualitySession
cp "$(dirname "$worker")/yorunge-factory" build/ToolQualitySession/yorunge-factory
swiftc "${flags[@]}" Sources/{LocalHTTP,ToolFactory,ToolQuality}.swift Tests/ToolQualityTests.swift -o build/ToolQualitySession/ToolQualityTests
build/ToolQualitySession/ToolQualityTests
mkdir -p build/ToolMaintenanceSession
cp "$(dirname "$worker")/yorunge-factory" build/ToolMaintenanceSession/yorunge-factory
swiftc "${flags[@]}" Sources/{LocalHTTP,ChatImage,ModelOptions,Library,Projects,HistorySearch,EmbeddingClient,VectorCache,SemanticText,SemanticIndex,MemoryPrivacy,Recall,CLIUpdates,VisualRequest,ReviewController,ManualReviewer,VisualReviewer,ContextMemory,TaskMemory,LongContext,SpecialistRouting,Performance,PerformanceStore,SkillStorage,SkillReviewer,SkillBook,SkillSession,PerformanceCapture,AtlasTrail,LiveAtlas,TeamSession,UnslothStream,SafeTerminal,TerminalAction,ProjectTools,ApprovalPolicy,FileActions,UndoStore,ProjectSnapshot,TimeVault,ProjectBrain,EvidenceCheck,BrainSession,PreviewTest,PreviewFiles,WorkspaceTask,ToolFactory,LocalTools,LocalCalculation,ToolRouting,ToolSemantics,ToolPhrases,ToolAgent,ToolIdentity,ToolQuality,ToolMaintenance,ToolKitchen,Session}.swift Tests/ToolMaintenanceTests.swift -o build/ToolMaintenanceSession/ToolMaintenanceTests
build/ToolMaintenanceSession/ToolMaintenanceTests
