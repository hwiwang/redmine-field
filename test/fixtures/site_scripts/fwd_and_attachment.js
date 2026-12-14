$(document).ready(function() {
    // 定义受限值的数组
    const restrictedValuesMC = ["5.3.07", "5.3.06", "5.3.05", "5.3.03", "5.3.02", "5.3.01", "5.2.07", "5.2.03", "5.1.11", "5.1.10", "5.1.08", "5.1.02", "4.1.17", "4.1.16", "4.1.15", "4.1.12", "4.1.04", "4.1.01", "2.3.05", "2.3.03", "2.3.01", "2.2.06", "2.2.05", "2.2.04", "2.2.02", "2.1.12", "2.1.11", "2.1.10", "2.1.09", "2.1.08", "2.1.06", "2.1.05", "1.2.16", "1.2.15", "1.2.13", "1.2.12", "1.2.10", "1.2.04", "1.1.11", "5.1.13", "5.1.01", "4.1.19", "4.1.18", "4.1.09", "2.1.18", "2.1.07", "2.1.04", "2.1.03", "2.1.01", "1.2.14", "1.2.11", "1.2.09", "1.2.08", "1.2.06", "1.2.02", "1.2.01", "1.1.01", "4.5.02", "4.5.01", "4.1.13", "2.1.13", "3.3.03", "3.3.02", "3.3.01", "3.2.10", "3.2.09", "3.2.08", "3.2.07", "3.2.06", "3.2.04", "3.2.02", "3.2.01", "3.1.06", "3.1.05", "3.1.02", "3.1.01", "1.1.09", "1.1.08", "1.1.07", "1.1.06", "1.1.05", "1.1.04", "1.1.03", "1.1.02"];
    
    const restrictedValuesFWD = ["5.3.08", "5.3.04", "5.2.06", "5.2.05", "5.2.04", "5.2.02", "5.2.01", "4.5.04", "4.5.03", "4.4.02", "4.4.01", "4.3.01", "4.2.01", "2.5.04", "2.5.03", "2.5.02", "2.5.01", "2.4.03", "2.4.02", "2.4.01", "2.3.02", "2.2.03", "2.2.01", "2.1.17", "2.1.16", "2.1.15", "1.2.03"];

    const restrictedValues = restrictedValuesFWD.concat(restrictedValuesMC);

    function validateForm(event) {
        // 验证1: FWD子系统限制检查
        const customFieldValue = $('#issue_custom_field_values_1').val();
        const trackerIdValue = $('#issue_tracker_id').val();

        if (restrictedValues.includes(customFieldValue) && ["4", "5", "8", "9"].includes(trackerIdValue)) {
            alert('The subsystem FWD was done for a while, please check or input with the Tracker of "Punch after FWD".');
            event.preventDefault();
            return false;
        }

        // 验证2: 文件上传检查
        // Find Custom Field 10 container
        let customField10Container = $('[name="issue[custom_field_values][10][dummy][file]"]').closest('.attachments_form, .attachments_fields');
        if (customField10Container.length === 0) {
            customField10Container = $('[id*="custom_field_values_10"]').closest('.attachments_form, .attachments_fields');
        }
        
        // Check Custom Field 10 for uploaded files
        let customField10FileInput = customField10Container.find('input[type="file"]');
        let customField10UploadedFiles = customField10Container.find('input.icon.icon-attachment.filename.readonly').filter(function() {
            return $(this).val() && $(this).val().trim() !== '';
        });
        
        // Check for any uploaded files on the page (Global File Detection)
        let newAttachmentsFiles = $('input.filename').filter(function() {
            return $(this).val() && $(this).val().trim() !== '';
        });
        
        // Validation logic
        const hasCustomField10Files = (customField10FileInput.val() && customField10FileInput.val() !== '') || customField10UploadedFiles.length > 0;
        const hasNewAttachments = newAttachmentsFiles.length > 0;
        
        if (!hasCustomField10Files && !hasNewAttachments) {
            alert('Please upload at least one picture to the location of either "As-found picture" or "Files".');
            event.preventDefault();
            return false;
        }

        return true;
    }

    // 绑定表单提交事件
    $('#issue-form').on('submit', validateForm);
    $('form').on('submit', validateForm);
    $(document).on('submit', 'form', validateForm);
    
    // 绑定提交按钮点击事件
    $('input[type="submit"], button[type="submit"]').on('click', function(e) {
        if (!validateForm(e)) {
            e.preventDefault();
            e.stopPropagation();
            return false;
        }
    });

    // 监听 issue_tracker_id 和 issue_custom_field_values_1 的变化
    $('#issue_tracker_id, #issue_custom_field_values_1').on('change', function() {
        // 重新绑定提交事件
        $('#issue-form').off('submit').on('submit', validateForm);
    });
});
