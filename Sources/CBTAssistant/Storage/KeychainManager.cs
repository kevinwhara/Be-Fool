using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using CBTAssistant.AI;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;

namespace CBTAssistant.Storage
{
    /// <summary>
    /// Interface defining secure credential storage operations for AI provider API keys.
    /// </summary>
    public interface IKeychainManaging
    {
        void SaveKey(string key, AIProviderKind provider);
        string GetKey(AIProviderKind provider);
        void DeleteKey(AIProviderKind provider);
        bool HasKey(AIProviderKind provider);
    }

    /// <summary>
    /// Native Windows Credential Manager service (Advapi32 CredWriteW / CredReadW / CredDeleteW)
    /// storing API keys securely in the user's Windows Vault (equivalent to macOS Keychain).
    /// </summary>
    public sealed class KeychainManager : IKeychainManaging
    {
        public static readonly KeychainManager Shared = new KeychainManager();

        public string ServiceName { get; private set; }
        private readonly Dictionary<string, string> _sessionFallbackVault = new Dictionary<string, string>();
        private readonly object _vaultLock = new object();

        public KeychainManager()
            : this("com.cbtassistant.apikeys")
        {
        }

        public KeychainManager(string serviceName)
        {
            ServiceName = string.IsNullOrWhiteSpace(serviceName) ? "com.cbtassistant.apikeys" : serviceName;
        }

        private string GetTargetName(AIProviderKind provider)
        {
            return string.Format("{0}:{1}_api_key", ServiceName, AIProviderKindExtensions.ToDisplayName(provider).ToLowerInvariant());
        }

        public void SaveKey(string key, AIProviderKind provider)
        {
            if (key == null) key = string.Empty;
            string target = GetTargetName(provider);
            byte[] byteArray = Encoding.UTF8.GetBytes(key);

            if (byteArray.Length > 512)
            {
                throw CBTError.KeychainOperationFailed(87);
            }

            IntPtr blobPtr = Marshal.AllocHGlobal(byteArray.Length);
            try
            {
                Marshal.Copy(byteArray, 0, blobPtr, byteArray.Length);

                CREDENTIAL cred = new CREDENTIAL();
                cred.Flags = 0;
                cred.Type = CRED_TYPE_GENERIC;
                cred.TargetName = target;
                cred.Comment = "Be Fool CBT Assistant API Key";
                cred.CredentialBlobSize = (uint)byteArray.Length;
                cred.CredentialBlob = blobPtr;
                cred.Persist = CRED_PERSIST_LOCAL_MACHINE;
                cred.UserName = Environment.UserName;

                if (!CredWriteW(ref cred, 0))
                {
                    int err = Marshal.GetLastWin32Error();
                    if (err == 5 || err == 1312) // ERROR_ACCESS_DENIED or ERROR_NO_SUCH_LOGON_SESSION in sandboxed token
                    {
                        lock (_vaultLock)
                        {
                            _sessionFallbackVault[target] = Convert.ToBase64String(byteArray);
                        }
                        CBTLogger.Shared.Info(CBTLogger.Shared.Storage, string.Format("Saved API key in isolated session vault for [{0}]", AIProviderKindExtensions.ToDisplayName(provider)));
                        return;
                    }
                    CBTLogger.Shared.Error(CBTLogger.Shared.Storage, string.Format("Failed to save Windows Credential for [{0}], Win32 error: {1}", provider, err));
                    throw CBTError.KeychainOperationFailed(err);
                }

                CBTLogger.Shared.Info(CBTLogger.Shared.Storage, string.Format("Successfully saved API key in Windows Credential Manager for [{0}]", AIProviderKindExtensions.ToDisplayName(provider)));
            }
            finally
            {
                Marshal.FreeHGlobal(blobPtr);
            }
        }

        public string GetKey(AIProviderKind provider)
        {
            string target = GetTargetName(provider);
            IntPtr credPtr;

            if (!CredReadW(target, CRED_TYPE_GENERIC, 0, out credPtr))
            {
                lock (_vaultLock)
                {
                    string b64;
                    if (_sessionFallbackVault.TryGetValue(target, out b64))
                    {
                        byte[] raw = Convert.FromBase64String(b64);
                        return Encoding.UTF8.GetString(raw).Trim();
                    }
                }
                return null;
            }

            try
            {
                CREDENTIAL cred = (CREDENTIAL)Marshal.PtrToStructure(credPtr, typeof(CREDENTIAL));
                if (cred.CredentialBlob == IntPtr.Zero || cred.CredentialBlobSize == 0)
                {
                    return null;
                }

                byte[] bytes = new byte[cred.CredentialBlobSize];
                Marshal.Copy(cred.CredentialBlob, bytes, 0, (int)cred.CredentialBlobSize);
                return Encoding.UTF8.GetString(bytes).Trim();
            }
            finally
            {
                CredFree(credPtr);
            }
        }

        public void DeleteKey(AIProviderKind provider)
        {
            string target = GetTargetName(provider);
            lock (_vaultLock)
            {
                _sessionFallbackVault.Remove(target);
            }

            if (!CredDeleteW(target, CRED_TYPE_GENERIC, 0))
            {
                int err = Marshal.GetLastWin32Error();
                if (err != ERROR_NOT_FOUND && err != 5 && err != 1312)
                {
                    throw CBTError.KeychainOperationFailed(err);
                }
            }
            CBTLogger.Shared.Info(CBTLogger.Shared.Storage, string.Format("Deleted API key in Windows Credential Manager for [{0}]", AIProviderKindExtensions.ToDisplayName(provider)));
        }

        public bool HasKey(AIProviderKind provider)
        {
            string key = GetKey(provider);
            return !string.IsNullOrWhiteSpace(key);
        }

        #region Win32 Advapi32 P/Invoke

        private const uint CRED_TYPE_GENERIC = 1;
        private const uint CRED_PERSIST_LOCAL_MACHINE = 2;
        private const int ERROR_NOT_FOUND = 1168;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct CREDENTIAL
        {
            public uint Flags;
            public uint Type;
            public string TargetName;
            public string Comment;
            public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
            public uint CredentialBlobSize;
            public IntPtr CredentialBlob;
            public uint Persist;
            public uint AttributeCount;
            public IntPtr Attributes;
            public string TargetAlias;
            public string UserName;
        }

        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool CredWriteW([In] ref CREDENTIAL userCredential, [In] uint flags);

        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool CredReadW(string target, uint type, int reservedFlag, out IntPtr credentialPtr);

        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool CredDeleteW(string target, uint type, int flags);

        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern void CredFree([In] IntPtr cred);

        #endregion
    }

    /// <summary>
    /// In-memory mock credential manager for isolated unit tests.
    /// </summary>
    public sealed class MockKeychainManager : IKeychainManaging
    {
        private readonly Dictionary<AIProviderKind, string> _storage = new Dictionary<AIProviderKind, string>();
        private readonly object _lock = new object();

        public MockKeychainManager()
        {
        }

        public void SaveKey(string key, AIProviderKind provider)
        {
            lock (_lock)
            {
                _storage[provider] = key;
            }
        }

        public string GetKey(AIProviderKind provider)
        {
            lock (_lock)
            {
                string val;
                if (_storage.TryGetValue(provider, out val))
                {
                    return val;
                }
                return null;
            }
        }

        public void DeleteKey(AIProviderKind provider)
        {
            lock (_lock)
            {
                _storage.Remove(provider);
            }
        }

        public bool HasKey(AIProviderKind provider)
        {
            lock (_lock)
            {
                string val;
                return _storage.TryGetValue(provider, out val) && !string.IsNullOrEmpty(val);
            }
        }
    }
}
