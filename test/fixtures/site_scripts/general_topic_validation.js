$(document).ready(function() {
    function validateForm(event) {
        const subjectValue = $('#issue_subject').val(); // 获取文本框的值
        const priorityIdValue = $('#issue_priority_id').val(); // 获取优先级值

        // 检查 #issue_subject 是否包含“通项”、“General”或“通用”，并且 #issue_priority_id 是否为 10 或 11
        if ((subjectValue.includes("通项") || subjectValue.includes("General") || subjectValue.includes("通用")) && ["10", "11"].includes(priorityIdValue)) {
            alert('General Topic please choice Punch C'); // 提示用户
            event.preventDefault(); // 阻止表单提交
            return false; // 结束函数
        }

        return true; // 允许表单提交
    }

    // 绑定表单提交事件
    $('#issue-form').on('submit', validateForm);

    // 监听 issue_priority_id 和 issue_subject 的变化
    $('#issue_priority_id, #issue_subject').on('change keyup', function() {
        // 重新绑定提交事件
        $('#issue-form').off('submit').on('submit', validateForm);
    });
});
