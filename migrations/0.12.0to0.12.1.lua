if storage.allowMigration == false then return end
-- Increase Quatron buffer for Data Assemblers and Network Access Points to 5000 --
for _, da in pairs(storage.dataAssemblerTable or {}) do
    da.energyBuffer = 5000
end
for _, nap in pairs(storage.networkAccessPointTable or {}) do
    nap.energyBuffer = 5000
end
