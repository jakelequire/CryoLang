// What LLD asks of LLVM's merger of Windows application manifests, answered
// as an LLVM built without libxml2 answers: it is not available.  LLVM's
// archive of it needs libxml2, which needs ICU, for an option of Microsoft's
// linker (/manifestinput) alone.

#include "llvm/Support/MemoryBuffer.h"
#include "llvm/WindowsManifest/WindowsManifestMerger.h"

namespace llvm::windows_manifest {

class WindowsManifestMerger::WindowsManifestMergerImpl {};

bool isAvailable() { return false; }

WindowsManifestMerger::WindowsManifestMerger() {}
WindowsManifestMerger::~WindowsManifestMerger() {}

Error WindowsManifestMerger::merge(MemoryBufferRef) {
  return createStringError(inconvertibleErrorCode(), "this LLD merges no manifests");
}

std::unique_ptr<MemoryBuffer> WindowsManifestMerger::getMergedManifest() { return nullptr; }

} // namespace llvm::windows_manifest
