CREATE TABLE
    IF NOT EXISTS `zentrix_beds` (
        `id` INT (11) NOT NULL AUTO_INCREMENT,
        `model` INT NOT NULL, -- signed: GTA model hashes in Lua are signed 32-bit
        `posX` FLOAT NOT NULL DEFAULT '0',
        `posY` FLOAT NOT NULL DEFAULT '0',
        `posZ` FLOAT NOT NULL DEFAULT '0',
        `heading` FLOAT NOT NULL DEFAULT '0',
        `owner` VARCHAR(64) NULL DEFAULT NULL,
        `refund_item` VARCHAR(64) NULL DEFAULT NULL,
        PRIMARY KEY (`id`) USING BTREE
    ) COLLATE = 'utf8mb4_general_ci' ENGINE = InnoDB;
