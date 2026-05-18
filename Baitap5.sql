-- =========================================================
-- HOSPITAL ADMISSION AUTOMATION
-- Database: RikkeiClinicDB
-- =========================================================
-- Mục tiêu:
-- 1. Tạo lịch khám (Appointments)
-- 2. Tìm giường trống trong khoa
-- 3. Gán bệnh nhân vào giường
-- 4. Toàn bộ quá trình phải nằm trong 1 transaction
-- 5. Nếu xảy ra lỗi => rollback toàn bộ
-- =========================================================

USE RikkeiClinicDB;

-- =========================================================
-- PHẦN 1. XÓA PROCEDURE CŨ
-- =========================================================
DROP PROCEDURE IF EXISTS FindAvailableBed;
DROP PROCEDURE IF EXISTS AdmitPatient;

-- =========================================================
-- PHẦN 2. PROCEDURE PHỤ
-- Tìm giường trống đầu tiên trong khoa
-- =========================================================
DELIMITER //

CREATE PROCEDURE FindAvailableBed(
    IN p_dept_id INT,
    OUT p_bed_id INT
)
BEGIN
    -- Mặc định nếu không tìm thấy sẽ trả về NULL
    SET p_bed_id = NULL;

    SELECT bed_id
    INTO p_bed_id
    FROM Beds
    WHERE dept_id = p_dept_id
      AND patient_id IS NULL
    ORDER BY bed_id
    LIMIT 1;
END //

DELIMITER ;

-- =========================================================
-- PHẦN 3. PROCEDURE MASTER
-- Tự động nhập viện
-- =========================================================
DELIMITER //

CREATE PROCEDURE AdmitPatient(
    IN p_patient_id INT,
    IN p_doctor_id INT,
    IN p_appointment_time DATETIME,
    IN p_dept_id INT,
    OUT p_message VARCHAR(255)
)
BEGIN
    DECLARE v_bed_id INT DEFAULT NULL;
    DECLARE v_new_appointment_id INT;
    DECLARE v_count INT DEFAULT 0;

    -- Bắt lỗi SQL
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_message = 'Lỗi hệ thống. Giao dịch đã được hoàn tác.';
    END;

    -- =====================================================
    -- BẮT ĐẦU TRANSACTION
    -- =====================================================
    START TRANSACTION;

    -- =====================================================
    -- CHECK 1: Khoa có tồn tại không?
    -- =====================================================
    SELECT COUNT(*)
    INTO v_count
    FROM Departments
    WHERE dept_id = p_dept_id;

    IF v_count = 0 THEN
        ROLLBACK;
        SET p_message = 'Từ chối: Khoa không tồn tại';

    ELSE
        -- =================================================
        -- CHECK 2: Bệnh nhân đang nội trú?
        -- =================================================
        SELECT COUNT(*)
        INTO v_count
        FROM Beds
        WHERE patient_id = p_patient_id;

        IF v_count > 0 THEN
            ROLLBACK;
            SET p_message = 'Từ chối: Bệnh nhân đang lưu trú';

        ELSE
            -- =============================================
            -- TẠO APPOINTMENT_ID MỚI
            -- =============================================
            SELECT IFNULL(MAX(appointment_id), 0) + 1
            INTO v_new_appointment_id
            FROM Appointments
            FOR UPDATE;

            -- =============================================
            -- TẠO LỊCH KHÁM
            -- =============================================
            INSERT INTO Appointments (
                appointment_id,
                patient_id,
                doctor_id,
                appointment_date,
                status
            )
            VALUES (
                v_new_appointment_id,
                p_patient_id,
                p_doctor_id,
                p_appointment_time,
                'Pending'
            );

            -- =============================================
            -- GỌI PROCEDURE PHỤ TÌM GIƯỜNG
            -- =============================================
            CALL FindAvailableBed(p_dept_id, v_bed_id);

            -- =============================================
            -- CHECK 3: Còn giường trống?
            -- =============================================
            IF v_bed_id IS NULL THEN
                ROLLBACK;
                SET p_message = 'Từ chối: Khoa hiện đã hết giường';

            ELSE
                -- =========================================
                -- GÁN BỆNH NHÂN VÀO GIƯỜNG
                -- =========================================
                UPDATE Beds
                SET patient_id = p_patient_id
                WHERE bed_id = v_bed_id;

                -- =========================================
                -- COMMIT TRANSACTION
                -- =========================================
                COMMIT;

                SET p_message = CONCAT(
                    'Nhập viện thành công. Đã xếp vào giường ',
                    v_bed_id
                );
            END IF;
        END IF;
    END IF;
END //

DELIMITER ;

-- =========================================================
-- PHẦN 4. RESET DỮ LIỆU KIỂM THỬ
-- =========================================================

-- Giường 201 trống
UPDATE Beds
SET patient_id = NULL
WHERE bed_id = 201;

-- Xóa các lịch khám test (nếu có)
DELETE FROM Appointments
WHERE appointment_id > 106;

-- Đảm bảo:
-- Bed 101 -> Patient 1
-- Bed 301 -> Patient 2
UPDATE Beds SET patient_id = 1 WHERE bed_id = 101;
UPDATE Beds SET patient_id = 2 WHERE bed_id = 301;

-- =========================================================
-- PHẦN 5. KIỂM TRA DỮ LIỆU BAN ĐẦU
-- =========================================================
SELECT * FROM Beds ORDER BY bed_id;
SELECT * FROM Appointments ORDER BY appointment_id;

-- =========================================================
-- TEST CASE 1: NHẬP VIỆN THÀNH CÔNG
-- Patient 3 chưa có giường
-- Department 2 có giường trống 201
-- =========================================================
CALL AdmitPatient(
    3,
    101,
    '2026-06-15 09:00:00',
    2,
    @msg1
);
SELECT @msg1 AS Message;

SELECT * FROM Beds WHERE bed_id = 201;
SELECT * FROM Appointments ORDER BY appointment_id DESC LIMIT 1;

-- =========================================================
-- TEST CASE 2: HẾT GIƯỜNG
-- Department 1 chỉ có bed 101 và đang có bệnh nhân 1
-- =========================================================
CALL AdmitPatient(
    3,
    101,
    '2026-06-15 10:00:00',
    1,
    @msg2
);
SELECT @msg2 AS Message;

-- =========================================================
-- TEST CASE 3: BỆNH NHÂN ĐANG NỘI TRÚ
-- Patient 1 đang ở bed 101
-- =========================================================
CALL AdmitPatient(
    1,
    101,
    '2026-06-15 11:00:00',
    2,
    @msg3
);
SELECT @msg3 AS Message;

-- =========================================================
-- TEST CASE 4: KHOA KHÔNG TỒN TẠI
-- =========================================================
CALL AdmitPatient(
    3,
    101,
    '2026-06-15 12:00:00',
    999,
    @msg4
);
SELECT @msg4 AS Message;

-- =========================================================
-- PHẦN 6. KIỂM TRA KẾT QUẢ CUỐI
-- =========================================================
SELECT * FROM Beds ORDER BY bed_id;
SELECT * FROM Appointments ORDER BY appointment_id;